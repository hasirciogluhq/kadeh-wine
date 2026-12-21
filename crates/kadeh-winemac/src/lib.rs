//! Native helpers for winemac.drv's unix side, exported with a C ABI
//! (see `include/kadeh_winemac.h`). Patches in `patches/` add thin C hooks that call them.
//!
//! Mouse: macOS reports pointer motion as fractional deltas, and winemac.drv turns them into
//! whole pixels by dropping the fraction, so slow moves lose motion. [`MouseAccum`] keeps the
//! fraction between events so no motion is lost.

/// Sub-pixel remainder of mouse motion, carried between events. C layout: two doubles.
#[repr(C)]
#[derive(Default, Clone, Copy, Debug, PartialEq)]
pub struct MouseAccum {
    pub rem_x: f64,
    pub rem_y: f64,
}

impl MouseAccum {
    /// Adds a delta and returns the whole pixels to send; the fraction stays for later.
    /// Non-finite input is ignored.
    pub fn push(&mut self, dx: f64, dy: f64) -> (i32, i32) {
        let (x, rx) = split(self.rem_x, dx);
        let (y, ry) = split(self.rem_y, dy);
        self.rem_x = rx;
        self.rem_y = ry;
        (x, y)
    }

    /// Drops the carried fraction (after a warp or focus change).
    pub fn reset(&mut self) {
        *self = Self::default();
    }
}

const EPSILON: f64 = 1e-9;

fn split(rem: f64, delta: f64) -> (i32, f64) {
    if !delta.is_finite() {
        return (0, rem);
    }
    let total = rem + delta;
    // A tiny bias toward the sign keeps rounding error (10 x 0.3 = 2.999…) from losing a pixel.
    let whole = (total + total.signum() * EPSILON).trunc().clamp(i32::MIN as f64, i32::MAX as f64);
    (whole as i32, total - whole)
}

/// C: `void kadeh_mouse_accum_push(KadehMouseAccum *acc, double dx, double dy, int *out_x, int *out_y);`
///
/// # Safety
/// `acc`, `out_x` and `out_y` must be valid, aligned pointers or null (then nothing happens).
#[no_mangle]
pub unsafe extern "C" fn kadeh_mouse_accum_push(
    acc: *mut MouseAccum,
    dx: f64,
    dy: f64,
    out_x: *mut i32,
    out_y: *mut i32,
) {
    if acc.is_null() || out_x.is_null() || out_y.is_null() {
        return;
    }
    let (x, y) = (*acc).push(dx, dy);
    *out_x = x;
    *out_y = y;
}

/// C: `void kadeh_mouse_accum_reset(KadehMouseAccum *acc);`
///
/// # Safety
/// `acc` must be a valid, aligned pointer or null.
#[no_mangle]
pub unsafe extern "C" fn kadeh_mouse_accum_reset(acc: *mut MouseAccum) {
    if let Some(acc) = acc.as_mut() {
        acc.reset();
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn slow_moves_add_up() {
        let mut acc = MouseAccum::default();
        let sum: i32 = (0..10).map(|_| acc.push(0.3, 0.0).0).sum();
        assert_eq!(sum, 3);
    }

    #[test]
    fn negative_moves_add_up() {
        let mut acc = MouseAccum::default();
        let sum: i32 = (0..4).map(|_| acc.push(0.0, -0.5).1).sum();
        assert_eq!(sum, -2);
    }

    #[test]
    fn direction_change_cancels_fraction() {
        let mut acc = MouseAccum::default();
        assert_eq!(acc.push(0.6, 0.0), (0, 0));
        assert_eq!(acc.push(-0.6, 0.0), (0, 0));
        assert!(acc.rem_x.abs() < 1e-12);
    }

    #[test]
    fn whole_moves_pass_through() {
        let mut acc = MouseAccum::default();
        assert_eq!(acc.push(5.0, -3.0), (5, -3));
        assert_eq!(acc, MouseAccum::default());
    }

    #[test]
    fn non_finite_is_ignored() {
        let mut acc = MouseAccum::default();
        acc.push(0.5, 0.5);
        assert_eq!(acc.push(f64::NAN, f64::INFINITY), (0, 0));
        assert_eq!(acc.push(0.5, 0.5), (1, 1));
    }

    #[test]
    fn huge_values_clamp() {
        let mut acc = MouseAccum::default();
        assert_eq!(acc.push(1e300, -1e300).0, i32::MAX);
    }

    #[test]
    fn c_abi_round_trip() {
        let mut acc = MouseAccum::default();
        let (mut x, mut y) = (0, 0);
        unsafe {
            kadeh_mouse_accum_push(&mut acc, 1.75, 0.25, &mut x, &mut y);
            assert_eq!((x, y), (1, 0));
            kadeh_mouse_accum_reset(&mut acc);
            kadeh_mouse_accum_push(std::ptr::null_mut(), 1.0, 1.0, &mut x, &mut y);
        }
        assert_eq!(acc, MouseAccum::default());
        assert_eq!((x, y), (1, 0));
    }
}
