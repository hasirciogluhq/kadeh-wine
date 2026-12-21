# Steam stuck at "loading user data"

Status: open. Last checked 2026-12-21 with Steam client 1797451042 on the `kadeh-wine-dev` runtime.

## Symptom

- Steam logs in, but the window stays on "loading user data" with a spinner.
- `logs/steamui_login.txt` reaches `WaitingForLibraryReady` and never reaches `Success`.
- Every five minutes it logs `Timed out waiting for library ready ... platform data not loaded`.
- While it waits, the main `steamwebhelper.exe` uses about 100% CPU, `steam.exe` about 35% and `wineserver` about 50%.
- The vendor Wine build, on the same prefix and with the same online login, goes from login to `Success` within about a second.

## What is fixed

| Problem | Cause | Fix |
| --- | --- | --- |
| Black Steam window | The vendor build appends `--no-sandbox --in-process-gpu --disable-gpu` to `steamwebhelper.exe` (except for `--type=crashpad-handler`). Our build did not. | ntdll reads `WINE_APPEND_CMDLINE`; kadeh sets it by default. |
| `Timed out waiting for network` (10-16 s) before login | `wineserver` was built without libinotify, so it had no directory change notifications. | `scripts/deps.sh` builds libinotify-kqueue; `wineserver` loads it from `lib/`. |

The network timeout is gone, but the hang after login is still there.

## How to read the post-logon line

`Received post-logon callback: L=..,P=..,A=..,R=..,C=..,I=..,CM=..,SKIP=..` comes from `CUserLoginController::OnPostLogonState` in `SteamUI.dll`. Disassembly shows:

- The callback carries a byte struct. The fields are L = byte 0, P = byte 1, A = byte 2, R = byte 3, CM = byte 4, C = byte 5, I = byte 6 and SKIP = byte 10.
- The decision does not use the printed fields. If byte 7 is set, the controller only stores a timestamp and keeps waiting. If byte 9 is clear, it moves on.
- So `I=1` is a symptom that comes with the wait, not the gate itself.
- An offline login always shows `I=0` and reaches `Success`. Only online runs say anything about the bug.

`platform data` means `CSteamDoc::RefreshSubscriptionMetadata`, which loads the license, app and package metadata.

## Where the client stops

`logs/content_log.txt`:

- Vendor build, good run: `Loaded Steam library folders configuration`, then `Loaded 1 apps from install folder "...steamapps\appmanifest_*.acf"` for C: and D: in the same second, then app state changes.
- Our build: `Loaded Steam library folders configuration`, then nothing more.

The code that logs `Loaded %u apps from install folder` (`steamclient64.dll`) reads `HKCU\Software\Valve\Steam\Apps\<id>` (`Installed`, `Updating`, `Running`) for each manifest.

## Thread stacks during the hang (winedbg)

- `IPC:CSteamEngine` is inside `CloseHandle` called from `steamclient64`.
- A `CJobMgr` worker is inside `GetLogicalDriveStringsA` → `GetLogicalDrives`, from `CWorkItemGetAvailableDriveList`.
- `GetLogicalDrives` lists the `\??` object directory, which is a `get_directory_entries` request to `wineserver`. That request was the top entry in a `wineserver` sample during the hang.
- The other threads are idle waits.

Checked and working on our build: `dir D:\steamapps\appmanifest_*.acf` (fast), and `vol C:` / `vol D:`. The prefix has only `c:` and `d:` in `dosdevices`.

## Ruled out

| Swap into our runtime (online login) | Result |
| --- | --- |
| Vendor `wineserver` + its libinotify | still stuck |
| Vendor unix-side `.so` files (ntdll, win32u, winemac, network, compat DB) | still stuck |
| Vendor loader | logged in offline only, so it proves nothing |
| Steam `-cef-*` flags | no change |
| `WINEMSYNC=1` | no change |

Static comparison of the two builds:

- PE modules (`x86_64-windows`, `i386-windows`) export the same symbols. Code sizes match apart from compiler noise, so the Windows side comes from the same source.
- The vendor build has extra modules we do not ship: `winegstreamer`, `winemetal`, the external `libvkd3d` DLLs, and vendor helper programs.
- The vendor compat DB has exactly one Steam rule, the `steamwebhelper.exe` command line above. The other rule types are command line append, exe path replacement, env vars, graphics backend and DLL overrides, and none of them target Steam.

## Next steps

1. Trace `GetLogicalDrives` call rate and the `\??` directory contents on both builds (`WINEDEBUG=+volume` or a small probe). A hot loop there fits the `wineserver` CPU.
2. Compare registry access to `HKCU\Software\Valve\Steam\Apps` between builds (`WINEDEBUG=+reg`) around the `Loaded library folders` line.
3. Swap the remaining Windows-side DLLs from the vendor build in groups, counting only online logins.

## Tools

The analysis used Python with capstone, pefile and lief:

- `xref.py`: finds code that references a string and disassembles around it.
- `around.py`: disassembles around backtrace offsets.
- `diff_pe.py`: compares the exports and code sizes of two runtimes.
- winedbg: `attach`, then `bt <tid>` from a `--file` script, because `bt all` crashes on one thread.
