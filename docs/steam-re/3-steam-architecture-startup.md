# Steam architecture, startup and IPC (static analysis)

Scope: how steam.exe, SteamUI.dll, steamclient64.dll, steamservice.exe and steamwebhelper.exe connect, what the startup order is, and whether any of them polls object directories. Static analysis only (strings, imports, disassembly) plus the existing logs. Client build 1797451042. Scripts and raw outputs: `an/agent3/` in the session scratchpad (`imports.py`, `strs.py`, `callers.py`, `who.py`, `e8range.py`, `lg.py`).

Related: see doc 1 (login state machine), doc 2 (library folder loading), doc 4 (Wine side).

## 1. Components

```
steam.exe (64-bit, bootstrapper + host)
  |-- loads steamclient64.dll   (engine: CSteamEngine, IPC server, content/app manager, jobs)
  |-- loads SteamUI.dll         (login controller, CSteamDoc, WebUI transport server, webhelper launcher)
  |        \- both in the steam.exe process; share tier0_s64 / vstdlib_s64
  |-- starts steamwebhelper.exe  bin\cef\cef.win64\   (CEF browser process, "main" helper)
  |        |-- child: --type=gpu-process (not started here: --in-process-gpu)
  |        |-- child: utility NetworkService, StorageService, ProcessorMetrics
  |        \-- child: --type=renderer (SP Shared JS Context, one per popup site)
  |-- steamservice.exe (bin\, 32-bit Windows service, only for install/driver tasks)
  \-- game processes (cs2.exe) + gameoverlayrenderer / GameOverlayUI
```

Three links matter for the hang:

1. steam.exe <-> webhelper: command stream over shared memory (`CSharedMemStream` / `CCrossProcessPipe`), see section 3.
2. webhelper JS <-> SteamUI.dll / steamclient64.dll: two loopback TCP websockets, `CWebSocketConnection (steamUI)` and `(clientdll)`, origin `https://steamloopback.host`. SteamUI logs them in `transport_steamui.txt` and `transport_client.txt`.
3. Games / overlay <-> steamclient64: "Steam3Master" pipe, see section 3.

The webhelper also loads steamclient64.dll itself (string `steamclient64.dll`, `SteamClientDll64`, `Steam_BGetCallback`, `Steam_GetAPICallResult` in steamwebhelper.exe), so it has its own steam API pipe.

## 2. Startup sequence (from logs and strings)

Order seen in the logs of one run (hang run 09:30:47 to 09:31:07; good run 08:31 for comparison):

1. steam.exe starts; `steamui_login` logs `Starting auto-login early`, `WaitingForNetwork`. SteamUI creates `WebUITransportController` (transport_steamui.txt "Initialized").
2. steam.exe starts the webhelper (`Startup - webhelper launched pid: N commandline: ...` in webhelper.txt; steam side strings `Started webhelper process %u`, `Failed connecting to webhelper process, started %0.2f ago`, `PushCommand: Restarting webhelper process due to IPC timeout`, and in SteamUI `Timed out waiting for webhelper init`, `RestartWebhelper`).
3. Webhelper starts its message loop, creates browser 65536 "SP Shared JS Context" (loads `https://steamloopback.host/index.html?...`). About 5-6 s after step 2 in both runs.
4. The JS opens the two websockets. Hang run: first `steamUI` websocket failed (`Connection rejected`, see section 4), retry after 1 s worked. Good run: no retry.
5. JS logs `SteamApp Init - Before Login` (both runs), `Login: OnLoginStateChange romocup 4` (state 4 in both).
6. Network wait ends (`Initiating LogOn`), logon success response, SteamUI enters `WaitingForLibraryReady`.
7. Good run only, within 1 s: steamclient64 logs in content_log `Loaded Steam library folders configuration`, then `Loaded N apps from install folder` for C: and D:; SteamUI reaches `Success`; JS logs `OnLoginStateChange 5`, `CloudStorage resuming`, `SteamApp Init - After Login`; webhelper creates `SP Desktop_uid0` (main window) at 08:31:26.
8. Hang run: content_log stops after `Loaded Steam library folders configuration`. JS never logs state 5 and never runs `After Login`. Webhelper creates only `SP DesktopLoginWindow_uid0` (the login window, with spinner) and nothing else. SteamUI logs `Timed out waiting for library ready ... platform data not loaded` every 300 s.

So the JS side is healthy and waits for the native side; the stall is native, between steamclient64's library-folder config load and the per-folder appmanifest load (doc 2). Code path (steamclient64): `CLoadAppStatesJob` (0x59ed90) -> 0x5b2bb0 -> mount library folders (0x59a84d, 0x5a1dcb, `GetDriveTypeA`) -> appmanifest loader 0x5af870 (logs `Loaded %u apps from install folder`).

## 3. IPC objects and names found

All names are from strings with disassembled references unless marked "string only".

| Mechanism | Name / format | Where | Notes |
| --- | --- | --- | --- |
| Steam pipe master | `Steam3Master` (override: `steam_master_ipc_name_override`) | steamclient64 0xa69f15, 0xa69fcb, 0xa6a38d (`CSteamClient::CreateGlobalUser`, `CreateSteamPipeInternal`) | name passed to 0x980460 / 0xa7a560 |
| Process pipe | `%s%s_SharedMemFile`, `%s%s_SharedMemLock`, prefix `Global\` or `Local\` | steamclient64 fn near 0x9d71a0 / 0x9d7929 (`processpipe_any.cpp`) | `CreateFileMapping` with an open DACL (null DACL via `SetSecurityDescriptorDacl`) |
| Start mapping | `Local\SteamStart_SharedMemFile`, `Local\SteamStart_SharedMemLock` | steamclient64 0x5f0560 | 0x400-byte `CreateFileMappingA` on the pagefile |
| DRM IPC | semaphores `STEAM_DIPC_CONSUME`, `SREAM_DIPC_PRODUCE` (sic), `STEAM_DRM_IPC` | steamclient64 0x78a612 | `CreateSemaphoreA`, max count 0x200 |
| Start/term events | `STEAM_START_ACK_EVENT_`, `STEAM_TERM_EVENT_` | string only | |
| Window class / mutex | `Valve_SteamIPC_Class`, `Global\Valve_SteamIPC_Class` | steam.exe 0x57e590 / 0x57e610 | single-instance check |
| Generic shared mem | `%s_mem`, `%s_mutex` (e.g. `SteamRemotePlayInput`, `SteamXInput`) | steamclient64 0xa24bc0, 0xb769d5; same code in SteamUI and webhelper | `IPC::Win32SharedMemory`, `IPC::Win32Mutex` (RTTI) |
| Webhelper command stream | `SteamChrome_MasterStream_Event_spid%u`, `SteamWebHelper_GPUProcPIDStream`, `GameOverlayRender_PIDStream`, `SteamWebHelper_SharedTextureCopyEvent` | steamwebhelper.exe 0x642c68, 0x665c08, 0x643150 | `CSharedMemStream` messages: `Failed to dupe shared mem handle (%d) to steam process`, `Timed out waiting for mutex in GetInternal()/PutInternal()` |
| Foreground permission | `SteamAllowSetForegroundEvent`, `SteamAllowSetForegroundCompleteEvent` | webhelper 0x640000, 0x640020; steamclient64 0x1555930 | |
| Secure desktop | `Global\SecureDesktopInput_mem`, `Global\SecureDesktop_MovieStream` | steamclient64 / SteamUI | game streaming, not startup |
| Service update | `Global\SteamServiceUpdateMutex` | steamservice.exe 0x2bf330 | only while updating |
| Webhelper child IPC | Chromium mojo named pipes (`\\.\pipe\mojo.*`) | libcef (imports `CreateNamedPipeW`, `ConnectNamedPipe`, `WaitNamedPipeW`) | standard Chromium |
| UI websockets | TCP 127.0.0.1, ports ephemeral | SteamUI WebUITransport | see section 4 |

Window messages: steam.exe imports `SendMessageW`, `MsgWaitForMultipleObjects`; steamclient64 imports `PostMessageA/W`, `SendMessageTimeoutW`; SteamUI imports `SendMessageTimeoutA`; libcef delay-imports `SendMessageTimeoutW`, `RegisterWindowMessageW`, `RegisterDeviceNotificationW`. The webhelper creates the browser output windows itself (`CBrowserComposerSystem::CreateOutputWindow`, `window: 00000000000500EA` in webhelper.txt) and steam.exe parents/positions them.

## 4. New finding: loopback websocket owner check (SteamUI.dll)

When SteamUI accepts a loopback TCP connection (fn 0x15d2e0, logs `Connection from: %s`), it calls fn 0x7d4510:

- `GetExtendedTcpTable(buf, &size, bOrder=0, AF_INET=2, TCP_TABLE_OWNER_PID_CONNECTIONS=4)`, called twice (size query, then data).
- Scans the rows for a row whose local address and local port equal the peer address and port of the accepted socket, with state 5 (ESTABLISHED). That row is the client end of the connection; it takes `dwOwningPid`.
- fn 0x7d3820 then compares the user SID of that pid with the SID of `GetCurrentProcessId()` (fn 0x7d2640 + `EqualSid`).
- If no row matches, or the SIDs differ: `TCP connection request`, `Rejecting connection attempt from unknown source`, `Connection rejected`.

Observed: the hang run 09:31:03 had one rejection, followed by a successful retry at 09:31:04. The good run 08:31 had none; rejections also appear in 03:38, 03:46, 03:47 runs and not in the other hang runs (07:27 to 09:23). So this is not the cause of every hang, but it shows the client relies on Wine's `GetExtendedTcpTable` owner pid and on `OpenProcess`/`OpenProcessToken` of the helper pid. It is a timing-sensitive lookup (the row may not yet be listed).

## 5. Polling loops

Import table scan (first pass) and call-site scan with function boundaries from `.pdata`:

- `GetLogicalDrives` / `GetLogicalDriveStringsA`: SteamUI 0x77ebe7, 0x77f0e2, 0x77f6f2 (system report / ValveSurvey, one-shot); GetLogicalDriveStringsA in a shared tier1 helper (steamclient64 0xdf1559, SteamUI 0x92f549): one call, grows the buffer and retries at most 4 times (`cmp r14d, 4`), then splits the multistring. Not a loop. Reached through `CWorkItemGetAvailableDriveList::ThreadProcess` and `YieldingGetAvailableDrives` (steamclient64 0xee5b1f, queues the work item through 0xe1b820 and yields). No direct callers found (vtable / job calls), so the call rate cannot be bounded statically. See doc 2.
- `QueryDosDeviceW`: steamwebhelper.exe 0x655d0 (strings `\??\`, `pipe\`; Chromium sandbox path code); libcef 0x89c34e0, 0x94620c0, and `base::DevicePathToDriveLetterPath` 0x13d7d60 (`GetLogicalDriveStringsW` + `QueryDosDeviceW`). Standard Chromium; called when a device path is converted, not polled.
- `ReadDirectoryChangesW`: libcef 0x13d97d0 (`FilePathWatcher`), SteamUI 0x931d1b, friendsui.dll and vgui2_s.dll import it (layout/file watchers, e.g. `CheckForLayoutFilesChanges`). Event driven (overlapped).
- `RegNotifyChangeKeyValue`: libcef 0x13c7890 (`base::win::RegKey::StartWatching`), SteamUI 0x5fae80 and 0x5faee0 (`Software\Microsoft\GameBar`, `BigPicture/...`). Event driven.
- `NotifyAddrChange`: steamclient64 0x9c6950, libcef 0x1983550 (`WatchForAddressChangeInternal`). Event driven.
- `FindFirstVolumeW`, `NtQueryObject`, `NtQuerySystemInformation`: libcef image-writer and process-info code; not hot.
- `NtQueryDirectoryObject`, `NtOpenDirectoryObject`: not imported by any of the Steam modules scanned (steam.exe, steamclient64, steamclient, SteamUI, steamwebhelper.exe, libcef, steamservice, crashhandler64, chrome_elf, friendsui, vgui2_s, tier0_s64, vstdlib_s64). Only kernelbase (GetLogicalDrives) would reach it.

Result: no polling loop on these APIs was found in the Steam code. The only in-Steam path to `\??` listing is the one-shot drive-list work item, plus the ValveSurvey system report.

Not done (cost): hand tracing of the `CJobMgr` scheduling for who re-queues the drive-list work item; the 220 MB libcef was scanned only for IAT call sites, not for callers.

## 6. Wine API differences that could matter (same source, two builds)

APIs used by the IPC above, with what could differ between the two builds:

| API | Used for | Possible difference |
| --- | --- | --- |
| `GetExtendedTcpTable(OWNER_PID_CONNECTIONS)` (nsiproxy / iphlpapi) | websocket owner check | macOS owner-pid support; unix side library |
| `OpenProcess`, `OpenProcessToken`, `EqualSid` | same check | server-side process/token access |
| `CreateFileMappingA/W`, `OpenFileMappingA`, `DuplicateHandle` (cross-process) | `CSharedMemStream`, process pipe | wineserver mapping and handle duplication; "Failed to dupe shared mem handle" |
| `CreateEvent/Mutex/Semaphore` with `Global\` / `Local\` names | all IPC names | `\BaseNamedObjects` and `\Sessions\N` object directory lookups in wineserver (`get_directory_entries`, `open_directory`) |
| `GetLogicalDriveStringsA`, `GetLogicalDrives`, `GetDriveTypeA/W`, `GetVolumeInformation*`, `GetDiskFreeSpaceEx*`, `GetVolumePathName*`, `GetVolumeNameForVolumeMountPoint` | drive list, library folder mount | mountmgr, `\??` directory, dosdevices |
| `NotifyAddrChange`, `GetAdaptersAddresses` | network up detection (the 10-16 s network wait) | nsiproxy |
| `ReadDirectoryChangesW`, `RegNotifyChangeKeyValue` | watchers | inotify (fixed in wineserver) / registry notifications |
| `MsgWaitForMultipleObjects(Ex)`, `SendMessageTimeout`, `RegisterWindowMessage` | UI loops | win32u / winemac |
| `WSAEventSelect`, `select` | sockets (client, SteamUI) | ws2_32 / afd |

Build differences from the task: no gstreamer (affects only media), no vendor compat DB (only the webhelper command line rule), the ntdll append patch (applied to steamwebhelper only), libinotify (fixed).

## 7. Ranked hypotheses

1. The native stall is in the library/app-state load job (`CLoadAppStatesJob` -> mount library folders -> `Loaded %u apps`), blocked on a Wine call that waits on `\??`/mountmgr (drive list work item and `IPC:CSteamEngine` in `CloseHandle`, doc 2/doc 4). Evidence: content_log stops exactly before the mount step; the winedbg stacks; wineserver `get_directory_entries`. Test: `WINEDEBUG=+timestamp,+volume,+file` (or a small probe calling `GetLogicalDriveStringsA` + `GetDriveTypeA("C:\\Program Files (x86)\\Steam\\")` and `D:\\steamapps` in a loop, timing each) inside the same prefix while Steam hangs; compare with the vendor build.
2. `CloseHandle` of a handle that is a cross-process shared object (the `IPC:CSteamEngine` stack): a `CloseHandle` that blocks usually means a handle type with a pending server request, for example a named pipe/mapping or a directory handle. Test: `WINEDEBUG=+server,+timestamp` for that thread only, or `winedbg` `info handles` (if available) on steam.exe during the hang; look for a handle type that differs from the vendor run.
3. The webhelper 100% CPU is a consequence, not the cause (guess): the login window shows an animated spinner (`images/steam_spinner.png` loaded in webhelper.txt) and the helper runs with `--in-process-gpu --disable-gpu` and `--use-angle=swiftshader-webgl`, so the animation is rendered in software on the browser process. The vendor run leaves the spinner within a second so the CPU use is not seen. steam.exe 35% and part of the wineserver 50% would then be frame transfer. Test: while hung, sample the webhelper main and compositor threads (winedbg `bt <tid>` from a `--file` script) and check whether they are in Chromium paint / swiftshader code rather than a Steam or drive API.
4. Owner-pid lookup for the websocket (section 4) is slow or racy in our build: the first connection was rejected in the last hang run. Probably not the cause of the hang (other hang runs had none), but it can delay JS init. Per doc 4, nsiproxy.so is the same in both builds (no owner-pid code difference), so a code difference is unlikely; a timing race (the table snapshot lacks the just-accepted connection) is possible but unverified. Test: `WINEDEBUG=+nsi,+iphlpapi` on the same run, or log `GetExtendedTcpTable` results with a small probe client on loopback and compare the two builds; check that `dwOwningPid` is the real pid and not 0.
5. Named-object lookups (`Global\...`, `Local\...`) differ in our wineserver (session object directories), making `CreateEvent/OpenEvent` of the IPC names slow. Test: `WINEDEBUG=+server` count of `open_directory` / `get_directory_entries` per second by pid and by name; if one process hammers it, the name is in the log.
6. Wine build differences outside the loaded set (doc 4) such as winegstreamer: low, no startup path found that uses media.

## 8. Facts for other docs

- Doc 2: GetLogicalDriveStringsA user is one-shot fn 0xdf1559 / 0x92f549; job `YieldingGetAvailableDrives` 0xee5b1f; mount chain 0x5b2bb0 -> 0x59a84d -> `GetDriveTypeA` 0x59a9ee, appmanifest loader 0x5af870.
- Doc 4: the owner-pid / user-SID check in section 4 and the object names in section 3 are the Wine surface to compare.
