# Wine build differences: our build vs the vendor build

Scope: why Steam hangs at "loading user data" on our build and not on the vendor build. Static analysis only (source, `otool`, strings, capstone). Nothing was run. Scripts and raw output are in the scratchpad `an/agent4/`.

## Summary

- The two builds come from the same source. Every binary compared is the same code apart from compiler noise: PE `kernelbase`, `ntdll`, `mountmgr.sys`, and the unix `ntdll.so`, `mountmgr.so`, `nsiproxy.so`, `wineserver`, `win32u.so`.
- `GetLogicalDrives` is not a hot loop on the Wine side. It costs about 15 cheap requests per call. The drive list is asked for only after Steam's library-folder mount check fails (see doc 2). The cause is therefore the failing mount check or something around it, not the drive enumeration.
- The real differences are in what ships next to the binaries, not in the binaries. They are listed in the configuration table below. None of them is a proven cause.

## API to wineserver request map

All paths verified in `wine/dlls/kernelbase/volume.c`, `wine/dlls/ntdll/unix/sync.c`, `wine/server/directory.c`.

| API | What it does | wineserver requests |
| --- | --- | --- |
| `GetLogicalDrives` | `NtOpenDirectoryObject(\DosDevices)`, then `NtQueryDirectoryObject(single_entry=1)` until it fails; sets a bit for each `X:` entry | `open_directory`, N+1 x `get_directory_entries` (index = context), `close_handle` |
| `GetLogicalDriveStringsA/W` | calls `GetLogicalDrives` once, formats the result | same as above |
| `QueryDosDeviceW(name)` | `NtOpenSymbolicLinkObject(\DosDevices\name)` + `NtQuerySymbolicLinkObject` | `open_symlink`, `query_symlink`, `close_handle` |
| `QueryDosDeviceW(NULL)` | lists `\DosDevices` like `GetLogicalDrives` | `open_directory`, `get_directory_entries` x N+1 |
| `GetDriveTypeW` | `NtOpenFile(\??\X:\)`, `FileFsDeviceInformation`, then (for DISK_FILE_SYSTEM, local, not removable) an `IOCTL_MOUNTMGR_QUERY_UNIX_DRIVE` to mountmgr.sys | file open/`get_handle_fd`, `create_file` for `\Device\MountPointManager`, `ioctl` to mountmgr, `close_handle` |
| `GetVolumeInformationW` | `NtOpenFile` on the volume (non-directory, then directory) and `GetVolumeInformationByHandleW`: label, serial, fs name via `FileFsVolumeInformation`/`FileFsAttributeInformation`; the unix side may ask mountmgr (`get_mountmgr_fs_info`, file.c:2378) | file open, mountmgr ioctl |
| `GetDiskFreeSpaceExW` | `NtOpenFile` on the root directory, `FileFsSizeInformation` (unix `fstatfs`) | file open, `get_handle_fd`; no mountmgr call |

Facts about `\??`:

- `\DosDevices` is a permanent symlink to `\??` (`server/directory.c:481`).
- Built-in entries: `GLOBALROOT`, `Global`, `NUL`, `PIPE`, `MAILSLOT`, `CON`, `CONIN$`, `CONOUT$` (server/directory.c:482-489).
- mountmgr.sys adds `C:`, `D:` (from the prefix `dosdevices` directory), and `Volume{guid}` links.
- On macOS mountmgr also runs a DiskArbitration loop (`diskarb.c`). It adds a drive letter for each removable disk and a `Volume{guid}` link for each browsable volume. Total is about 15 entries.
- `get_directory_entries` walks the hash table to the index (`find_object_index`, "not efficient at all"), so a full listing is O(N^2) with N about 15. This is cheap and cannot explain 50% CPU on its own. It does need a very high call rate to show up.
- The loop in kernelbase ends on `STATUS_NO_MORE_ENTRIES`. Context moves forward by one each call, so it cannot repeat.
- The extra vendor hooks in this area are only environment variables: `CX_HACK_REMOTE_DRIVES` (volume.c:599, makes the listed drive letters report DRIVE_REMOTE) and `CX_HACK_FILESYSTEM_TYPE` (volume.c:192, reports `UNIXFS` instead of `NTFS`). Both are in our source too and do nothing unless the variable is set. Whether the vendor environment sets them for Steam is unknown.

## Configuration differences

Our configure line is in `build/obj/config.log`. It uses `--without-gstreamer --without-sdl --without-krb5 --without-netapi --without-usb --without-dbus --without-gettext ... --with-coreaudio --with-gnutls --with-vulkan --with-mingw`. Build flags: `-g -O2 -fcf-protection=none -fno-stack-protector`. Our wineserver and unix libraries have the build directory baked in (`/Users/.../build/dist/{bin,lib/wine,share/wine,share/wine/nls}`). The vendor build has `/opt/cxoffice/...` baked in. Both locate their files relative to the executable first, so this has no effect when the runtime is relocated (not verified at runtime).

| Item | Ours | Vendor | Likely effect |
| --- | --- | --- | --- |
| `winegstreamer.so` and PE `winegstreamer.dll`, glib/gst dylibs in `lib64` | absent | present | No Media Foundation/GStreamer path. Steam's login UI does not use it as far as I know. Low. |
| `winebus.so` with SDL (`libSDL2` in `lib64`, 55 `SDL_*` symbols loaded with dlopen) | `--without-sdl`, text 22 KB | text 36 KB, SDL game controller and haptics | Controller enumeration differs. Steam Input could notice. Low for this hang. |
| `cxcompatdb.so` (compat DB) and `winelib.so` | absent | present | The compat DB has one Steam rule, already reproduced by `WINE_APPEND_CMDLINE`. `winelib.so` is unknown (guess: dlopen helper). Low. |
| Vendor-only PE programs (`cxkeepalive.exe`, `cxmanip.exe`, `cxdummy.exe`, `cxnative.exe`, `cxwget.exe`, `cxmklnk.exe`, `cxinstallfonts.exe`, `ctfmon.exe`, `ddhelp.exe`, ...) | absent | present | Only matter if something starts them. Unknown. Low. |
| `share/wine/gecko`, `share/wine/mono` | absent | present | No effect on Steam login. |
| `share/wine/fonts`: Bitstream Vera set and `ume-ui-gothic.ttf` | absent | present | Different fallback fonts for the Chromium UI. Could change webhelper layout/CPU. Guess only. |
| `wine.inf`, `nls/*` | same | same | none (identical, `diff` is empty) |
| `lib/dxvk`, `lib/dxmt`, `lib64/apple_gptk`, `lib/perl`, `lib/python`, `bin/cx*` | partly | present | Not used by the Steam login. |
| `libinotify` | `@executable_path/../lib/libinotify.0.dylib`, built by `scripts/deps.sh` | `@rpath/libinotify.0.dylib` | Wineserver swap with the vendor copy did not fix it. Low. |
| `wine_version` string | `wine-11.0` | `wine-11.0-8726-g2e2f5fca349` | Only visible to programs that read the Wine version. Steam does not. Low. |
| Linked system frameworks and dylibs of `ntdll.so`, `mountmgr.so`, `win32u.so`, `winemac.so`, `wineserver` | same set | same set | none |
| `HAVE_*` in our `config.h`: `HAVE_FSTATFS`, `HAVE_GETATTRLIST`, `HAVE_SYS_MOUNT_H`, `HAVE_SYS_INOTIFY_H`, `HAVE_KQUEUE`; no `HAVE_SYS_STATFS_H` | as listed | The vendor `ntdll.so` calls `fstatfs$INODE64` in the same places | none found |

## Code differences found in the binaries

Method: for each file, an ordered list of calls to imported functions plus referenced C strings was extracted with capstone (`callseq.py`), then compared as a multiset (`evbag.py`) to remove reordering and inlining noise.

- `mountmgr.so`: identical. Text 16961 vs 16913 bytes; the only event differences are 3 `strlen` calls and a moved string. DiskArbitration, SystemConfiguration and Security frameworks are linked in both.
- `nsiproxy.so` (owner pid of TCP connections, asked by agent 3): identical. 28003 vs 28051 bytes of text, differences 2 `strlen` and 1 `free`.
- `ntdll.so`: same, with our two patches visible (`WINE_APPEND_CMDLINE`, `WINEDLLPATH_PREPEND*`, `CX_ALT_LOADER_SOCKET` handling). All other differences are reordering or the baked-in paths. The vendor build has `/opt/cxoffice` where we have the build path.
- `wineserver`: no code difference in the directory, mapping, fd or inotify paths. Differences are reordering, a few inlined asserts, and baked-in paths. (An earlier worry: the string `Wine placeholder DLL` is absent from the vendor wineserver. It is present in the vendor ntdll.so and is probably compared with immediates there. This is a compiler difference, not a code difference.)
- `win32u.so`: the vendor build is 30 KB smaller. The event differences are inlining (about 1000 `bzero` calls, `floor`, `roundf`). No missing feature; `libfreetype.6.dylib` vs `libfreetype.dylib` is the only visible string difference.
- PE `kernelbase.dll` `GetLogicalDrives`: the same logic in both. It opens `\DosDevices` with access `FILE_LIST_DIRECTORY`, calls `NtQueryDirectoryObject` with single entry, buffer 0x400, and checks name length 4 and `:` at index 1. Only register allocation differs.
- PE strings in `kernelbase`, `ntdll`, `mountmgr.sys`: after dropping debug sections, the only differences are compiler noise and the mixed-up byte patterns. No function or string is missing on either side.
- Exports of all PE modules are the same (already known).

Not checked: PE code of every module beyond the three above. A byte-level PE comparison per function needs symbols; the vendor files are stripped.

## What this means

Because the Wine code is the same and swapping `ntdll.so`, `win32u.so`, `winemac.so`, `wineserver` and the network libraries did not change the result, a code difference in the Wine unix side is unlikely. What is left:

1. An environment or launch difference (variables the vendor launcher sets, working directory, how the process tree is started).
2. Something in the prefix that the two builds treat differently (registry values written when the other build ran `wineboot`).
3. The files only the vendor ships (fonts, SDL for winebus, gstreamer, helper programs).
4. The Steam side: the library-folder mount check fails on our run (doc 2), possibly because of the data it gets (volume type, free space, `libraryfolder.vdf`).

## Ranked hypotheses and tests

1. The mount check on the D: library fails because of the volume information, not the enumeration. Test: run the same Steam start with `WINEDEBUG=+volume,+file,+mountmgr` and read what `GetDriveTypeW`, `GetDiskFreeSpaceExW` and `GetVolumeInformationW` return for `C:\` and `D:\`. Compare with a vendor run. Quick standalone variant: a small PE program calling those three functions; its output on both runtimes. A different value, for example `DRIVE_REMOTE` (4) for `D:`, would explain the "3 s work-item path" in doc 2. Related switch: `CX_HACK_REMOTE_DRIVES` and `CX_HACK_FILESYSTEM_TYPE` in the vendor environment.
2. The environment differs. Test: dump the environment of the running `steam.exe` in both runs (`WINEDEBUG=+process` shows the loader environment, or compare kadeh's launch code for the two runtimes) and set the missing variables.
3. The prefix keeps a registry state written by the other build. Test: create a fresh prefix with each runtime, run Steam once online with each, and compare `HKCU\Software\Wine`, `HKLM\Software\Wine\Drives` and `HKLM\System\MountedDevices`. No `MountedDevices` key is in the current `system.reg`. Do not reuse the cs2 prefix for this.
4. Missing vendor files change Steam or the webhelper behaviour (fonts, SDL in `winebus`). Test: copy `share/wine/fonts/Vera*.ttf` and `ume-ui-gothic.ttf` into a copy of our runtime and run the online login; separately copy the vendor `winebus.so` and `lib64/libSDL2*` (the `winebus.so` swap is safe to try as a file swap). Use the result as a bisect step.
5. The wineserver burn is a side effect of polling by Steam on a failing check (retries of the drive list work item), not a Wine fault. Test: count requests with `WINEDEBUG=+server` (rate of `get_directory_entries`), then check whether the rate stops once hypothesis 1 is fixed.
6. A directory change notification (libinotify-kqueue) path differs. Already improved by `libinotify` and swapped with the vendor copy without change. Re-test only if 1-4 fail: `WINEDEBUG=+file,+server` around `ReadDirectoryChangesW`.

## Unverified

- Whether the vendor run sets `CX_HACK_*` variables: unknown.
- Runtime values of the volume APIs on each build: not measured.
- Behaviour of mountmgr under the Seatbelt profile (DiskArbitration mach lookup may be denied): not checked, same for both builds if they share the profile.
