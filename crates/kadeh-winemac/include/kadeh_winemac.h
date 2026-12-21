/* C interface of the kadeh-winemac static library (crates/kadeh-winemac/src/lib.rs).
 * SPDX-License-Identifier: LGPL-2.1-or-later */
#ifndef KADEH_WINEMAC_H
#define KADEH_WINEMAC_H

/* Sub-pixel remainder of mouse motion, carried between events. */
typedef struct KadehMouseAccum
{
    double rem_x;
    double rem_y;
} KadehMouseAccum;

/* Adds a delta and writes the whole pixels to send; the fraction stays in acc. */
void kadeh_mouse_accum_push(KadehMouseAccum *acc, double dx, double dy, int *out_x, int *out_y);

/* Drops the carried fraction (after a warp or focus change). */
void kadeh_mouse_accum_reset(KadehMouseAccum *acc);

#endif /* KADEH_WINEMAC_H */
