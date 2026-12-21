# steamclient64.dll: library folder loading and the drive list

Static analysis only (capstone on `steamclient64.dll`, client 1797451042). All addresses are RVAs. Statements marked "guess" are not shown by the disassembly. Scripts and raw output: `an/agent2/` in the scratchpad (`dis.py`, `rtti.py`, `lea_disp.py`, `vt.py`, `d_*.txt`).

## Short answer

- The code between "Loaded Steam library folders configuration" and "Loaded %u apps" runs as one job, `CLoadAppStatesJob::Run` (0x59ed90). It calls `LoadLibraryFolders` (0x5b2bb0) and then `PopulateAppStates` (0x5b3fa0). The "Loaded %u apps" line is written later by a work item (0x5af870) that `PopulateAppStates` queues.
- Our log has no "Loaded 0 apps ... C:\" line either. That line needs no D: access, so `PopulateAppStates` never queued anything. The job is stuck inside `LoadLibraryFolders`, after the "Loaded Steam library folders configuration" line (0x5b2e6f).
- The only place inside `LoadLibraryFolders` that calls `CWorkItemGetAvailableDriveList` is the mount-failure branch for a library folder read from the vdf. So the mount check of that folder (D:\ in the good run's log) returned false on our build, and the job then waits for the drive list. That wait never finishes.
- The `I=1` blocker in the post-logon job (see doc 1) is exactly "a mounted library folder is still marked dirty". The default folder is added with the dirty flag set, and only `PopulateAppStates` clears it. So `I=1` follows from the stall above.
- Static analysis cannot say which check fails or why the drive list wait never ends. Ranked hypotheses and tests are at the end.

## Call chain

```
CLoadAppStatesJob::Run                      0x59ed90
  if CApplicationManager.folderCount == 0:  [0x1ac7418]+0x2170
    CApplicationManager::LoadLibraryFolders 0x5b2bb0   (this = engine+0x20c0)
  CApplicationManager::YieldingPopulateAppStates 0x5b3fa0
  notify "CLoadAppStatesJob"                0x65d100 (+0x13c8 of the user object)
```

`engine` is the global at 0x1ac7418. `CApplicationManager` is embedded at engine+0x20c0, so its folder vector is at engine+0x2160 (count at +0x2170, element size 0x70; +0x2c = mounted, +0x2d = needs scan, +0x2e = flag set from 0xee4cc0 "BIsDirectoryWritable", inverted).

### LoadLibraryFolders (0x5b2bb0, applicationmanager.cpp)

1. 0x5b2c2f: allocate a KeyValues "LibraryFolders".
2. 0x5b2cb0: build `<steamdir>/steamapps/libraryfolders.vdf` (`%s/%s/%s`, steam dir from engine+0x1060), `0xee4ec0` loads it (work item, see below), `0xe6b020` parses it. On failure it logs `Load failed` / `Parse failed` and retries with `config` (0x5b2e60), then logs "Steam library folders configuration will be reset".
3. 0x5b2e6f: logs `Loaded Steam library folders configuration: %s`. This is the last line in our log.
4. 0x5b2f34..0x5b3484: adds the default folder (steam install dir) with the inline AddLibraryFolder code. Its temp struct has `mounted=1, needs-scan=1` set up front (`mov word [rbp-0x14], 0x101` at 0x5b2ff7), so the mount call at 0x5b309b is skipped and the drive list is not requested for this folder.
5. 0x5b35e0..0x5b3ee7: loop over the vdf's folder entries (`path`, `label`, `contentid`, `totalsize`, `update_clean_bytes_tally`, `time_last_update_verified`, `apps`). For each entry the struct starts with mounted=0 (`mov word [rsp+0x7c], 0` at 0x5b3613). Then:
   - 0x5b3a15: `0x59e3d0(path, 0, 0, 0)` = mount attempt.
   - If it returns false: 0x5b3a26 calls `YieldingGetAvailableDrives` (0xee5af0) and tries every drive letter that is not a prefix of the path (0x59e880 on the drive, then `0x59e3d0(path, 0, drive, contentid)`).
   - Then it checks duplicates (`V_strnicmp`, "same path already mounted", "subfolder of existing folder") and appends the folder (0x5994d0). No log line is written on a plain mount failure; the folder is simply added unmounted.
6. 0x5b3f02: broadcast and return.

The same logic exists as a standalone function at 0x59a84d (strings "Failed adding library folder", used for `AddLibraryFolder` calls from elsewhere). Its drive-list call is at 0x59a97b. Other callers of 0xee5af0: 0x5a1f5e and 0x5b0fc9 (not analysed further, same pattern next to a 0x59e3d0 call).

### YieldingPopulateAppStates (0x5b3fa0)

For each folder with `mounted` set and `needs-scan` set (0x5b4096..0x5b40c0):

1. Builds `<path>/steamapps`, pattern `\%s_*.acf` with `%s` = "appmanifest" (0x19c7b68), job name "CApplicationManager::YieldingPopulateAppStates".
2. Allocates a work item (0x108 bytes), sets `[item+0xe8] = 0x5af870` (the function to run), `+0xf0` = result map, `+0xf8` = folder path, `+0x100` = folder index, queues it with `0xe01f10` (AddWorkItem).
3. Clears `needs-scan` (0x5b43a0). A folder that is not mounted logs "Install folder %s not mounted." (0x5b4068).
4. After the loop (0x5b448a..) it waits for the items and merges their app maps (reads `[map]+0x298` etc.), then updates app states.

If no folder is mounted+dirty, nothing is queued and no "Loaded %u apps" line appears for that folder.

### The work item 0x5af870 (runs on a work-pool thread)

Signature (index, folder path, result map). Steps, in order:

- 0xdec140 builds a directory iterator (FindFirstFile style) for `<path>\appmanifest_*.acf`; 0xdeea50 tests validity; the loop at 0x5af8c0 takes each name, `V_atoi` on the part after the prefix to get the app id, allocates a `CAppInfo`-like object (0x368 bytes, 0x5db110) and checks it with 0x5dcfc0.
- Registry: three reads via 0x16b820 (`sprintf` of `%s\Apps\%d` with `Software\Valve\Steam`) and 0x9de460 (registry value helper, hive 2 = HKCU): `Installed` (default 1), `Updating` (default 0), `Running` (default 0).
- Inserts the id into the result map (red-black tree on `[rbx+0x30]`).
- 0x5af870 end (0x5afb22): `Loaded %u apps from install folder "%s".` (our build never reaches this).
- Afterwards 0x5af6b8..0x5af6e8 post state changes (0x5ad290, 0xa93c40, 0x66a7f0).

No directory change notification is registered in this code (steamclient64.dll has no such import; see "Wine APIs" below). So the new libinotify support does not enter this path directly.

## Work items: how file I/O is done

Every filesystem helper (`BIsValidDirectory`, `BIsDirectoryWritable`, `BIsSameFilesystem`, `BGetFreeDiskSpace`, `BLoadFileIntoBuffer`, `GetAvailableDrives`, ...) has the same shape (0xee4ae0, 0xee4ce0, 0xee4ea0, 0xee4ec0, 0xee5af0):

```
if (BThreadFileIOAllowed() || no current job)  run synchronously on this thread
else  allocate CWorkItem, queue it (0xe1b820), yield the job with infinite timeout (0xe020a0(job, name, 0, -1))
```

Inside a job (`LoadLibraryFolders` is one) the real call runs on a work-pool thread, and the job resumes when the item completes. A lost or never-run work item therefore blocks the job forever; there is no timeout on these waits (r9 = -1). The one exception is the "network-aware" directory check below.

Work item names (vtable 0x1630160 and neighbours, names at 0xee5470..0xee5500): `CWorkItemGetAvailableDriveList`, `CWorkItemGetFreeDiskSpace`, `CWorkItemLoadFileIntoBuffer`, `CWorkItemSaveBufferToFile`, `CWorkItemSetFileSize`.

## CWorkItemGetAvailableDriveList

- Requester: `YieldingGetAvailableDrives` 0xee5af0 (callers 0x59a97b, 0x5a1f5e, 0x5b0fc9, 0x5b30ac, 0x5b3a26). It creates the item (ctor at 0xee5b10..0xee5b9c, vtable 0x1630160, slot 2 = name, slot 4 = ThreadProcess), queues it and yields (job name string "YieldingGetAvailableDrives").
- `ThreadProcess` = 0xee5510. It calls 0xdf1550 once and swaps the result into the item. Not a loop.
- 0xdf1550: `GetLogicalDriveStringsA(0x800, buf)` (call at 0xdf15bf, return address 0xdf15c5). If the return value is >= the buffer size it grows the buffer and calls again at 0xdf166d, at most 4 times (counter `r14d`, `cmp r14d, 4`). Then it splits the multi-string into a vector of `X:\` strings. Expected result: a value below 0x800 (Wine returns 4 bytes per drive, so 8 for C: and D:), and the strings `C:\`, `D:\`.
- No polling: nothing in this chain repeats the call on a timer. Repeats come only from more callers hitting the mount-failure branch (each folder, each retry).
- Wine side of that call: kernelbase `GetLogicalDriveStringsA/W` -> `GetLogicalDrives` -> `NtOpenDirectoryObject(\DosDevices)` + `NtQueryDirectoryObject(single_entry)` loop until a non-success status (see doc 4: not a hot loop, about 15 entries).

## 0x59e3d0: the mount check and its APIs

`0x59e3d0(CLibraryFolder *f, bool bForce, const char *replaceDrive, uint64 replaceContentID)`:

| Step | Code | API / result expected |
| --- | --- | --- |
| path fixup | 0x59e45a, only with a replace drive | `V_TruncateAbsolutePathToDiskIdentity`, `V_MakeRelativePath` |
| directory check | 0x59e4d7 -> 0x59e880 | in a job: `V_strncpy(buf, path, 4)`, `GetDriveTypeA("D:\")`. If the type is 4 (DRIVE_REMOTE) and `bForce` is false: work item "BYieldingNetworkAwareIsValidDirectory" with a 3000 ms timeout field (0xbb8 at +0xe8). Otherwise `BIsValidDirectory` (0xee4ea0 -> work item -> 0xdee300). 0xdee300 converts the path to `\\?\X:\...` and calls `GetFileAttributesW`; expects a value other than -1 with `FILE_ATTRIBUTE_DIRECTORY` (0x10) set |
| free space | 0x59e504 -> 0xee4ae0 | work item "BYieldingGetFreeDiskSpace" -> 0xded8c0 -> `GetDiskFreeSpaceExW(L"\\?\D:\...")`; expects non-zero. A failure returns false from the mount check here (0x59e50b -> 0x59e83e sets mounted=0) |
| marker file | 0x59e511 -> 0xee4ec0 | load `<path>\libraryfolder.vdf` (work item `LoadFileIntoBuffer`, text mode). Missing file is not fatal: the code skips to 0x59e6fd. If present it reads `contentid` and `label` |
| finish | 0x59e6fd | sets mounted=1, `needs-scan=1` if it was not mounted before, writable flag from `BIsDirectoryWritable` (0xee4cc0 -> 0xdedd10), and may compare `steam.dll` sizes (0xdf1b20) |

The mount check returns false only if the directory check or the free-space query fails (or the contentid check with `replaceContentID` fails). In the hung run, none of the "Failed adding library folder ..." messages appear, but those are logged only for duplicates, relative paths and the like, not for a failed mount.

The `\\?\` form is built by hand (0xdee37e etc.), so `GetFileAttributesW` and `GetDiskFreeSpaceExW` see `\\?\D:\` for a D: drive root. Whether Wine treats `\\?\D:\` the same in both builds is for doc 4 (they report identical PE and unix code for the volume calls).

## IPC:CSteamEngine thread in CloseHandle

Stack (from the report): CloseHandle <- 0x982d3a <- 0xe664fe <- 0xe1315a <- 0x98484e <- 0x983c46.

- 0x982d3a is the return address after `ThreadIsProcessIdActive` (tier0_s64.dll 0x14410): `OpenProcess(SYNCHRONIZE, FALSE, pid)`, `WaitForSingleObject(h, 0)` == WAIT_TIMEOUT means alive, then `CloseHandle(h)` (the frame in CloseHandle).
- Caller: 0x982cc0 in `ipcserver.cpp` (CIPCServer). Every call re-schedules itself with 2 000 000 microseconds (`0xe672c0(this+8, 0x1e8480)` at 0x982cda), then walks the connected IPC clients (linked list at this+0x40, head index at +0x50), skipping its own pid and repeated pids, and drops a client whose process is gone (virtual call at +0xa0).
- 0xe664fe is `pBaseScheduledFunction->Run()` (virtual call at +8); 0xe1315a is the scheduler loop (`CScheduledFunction` runner, 0xe12f80 is called from 0x98484e); 0x983c46 is the engine thread proc.
- So this is a periodic, bounded liveness check (about one OpenProcess, wait and close per client every 2 s), not a loop. Being in CloseHandle at the sample time is probably just a wineserver round trip (guess: seen slow because wineserver was busy). It is not related to library loading.

## Wine APIs on these paths (where two builds could differ)

| API (module) | Where | Notes |
| --- | --- | --- |
| `GetLogicalDriveStringsA` -> `GetLogicalDrives` (kernelbase) | 0xdf15bf, 0xdf166d | `\DosDevices` directory listing, server request `get_directory_entries`; doc 4 says it is not a hot loop |
| `GetDriveTypeA` -> `GetDriveTypeW` | 0x59e8b4, 0x59a9ee | `NtQueryVolumeInformationFile(FileFsDeviceInformation)`; a result of 4 changes the code path (3 s network-aware check) |
| `GetFileAttributesW` on `\\?\X:\` | 0xdee3e5 | NT path `\??\D:\`, needs the dosdevices symlink |
| `GetDiskFreeSpaceExW` on `\\?\X:\` | 0xded9cb | `FileFsSizeInformation` -> statfs on the host directory |
| `CreateFile` / `ReadFile` style loader for libraryfolder.vdf, libraryfolders.vdf | 0xee4ec0 | |
| `FindFirstFileW` / `FindNextFileW` | iterator 0xdebf10, 0xdf1930 | for `appmanifest_*.acf` |
| registry (advapi32/kernelbase) | 0x9de460 | `HKCU\Software\Valve\Steam\Apps\<id>` values `Installed`, `Updating`, `Running` |
| `OpenProcess`, `WaitForSingleObject`, `CloseHandle` | tier0 0x14410 | IPC client liveness |
| `Enter/LeaveCriticalSection`, `SleepEx`, `Set/Reset` of `CThreadEvent` | job manager, work pool | wait and wake of yielded jobs |

steamclient64.dll imports no `FindFirstChangeNotification` or `ReadDirectoryChangesW` at all (checked). It imports `GetVolumeInformationA/W` (used at 0xded897, 0xdedbcf, 0xdf2700 in fileio helpers, probably `BIsSameFilesystem` and similar; not traced on this path). The libinotify change therefore does not act through these APIs on the library-loading path (guess: it can still matter for the thread pool through other code, see hypothesis 4).

## Which `I` condition holds (doc 1)

`CUserAppManager::vtable[0x88]` (0x59d5a0), see doc 1. It is true when any of: folder count is 0; some folder is `mounted && needs-scan`; or the lookup `0xe1fa90(engine+0x270, this+0x110)` is non-null. In the hung run the default folder is added with mounted=1 and needs-scan=1 (step 4 above), so condition 2 is true as soon as `LoadLibraryFolders` has added it, and stays true until `PopulateAppStates` queues the scan. That is the exact reason for `I=1`. (Guess: the log never shows folder count 0 because the default folder is appended before the vdf entries; this cannot be checked from the log.)

## Ranked hypotheses

1. **The mount check for a vdf folder fails and the drive-list job never completes.** The only drive-list requester reachable from `LoadLibraryFolders` is the mount-failure branch, and a worker was seen inside `GetLogicalDriveStringsA`. After the list, the job runs more mount checks (each may queue more work items).
   - Test A (probe, no Steam): a small Windows exe in the same prefix that prints `GetDriveTypeA("D:\")`, `GetFileAttributesW(L"\\?\D:\")`, `GetDiskFreeSpaceExW(L"\\?\D:\")`, `GetFileAttributesW(L"D:\libraryfolder.vdf")` and `GetLogicalDriveStringsA`, with timing, run on both builds. Expected on the good build: type 3 (or 4), attributes with 0x10, non-zero free space.
   - Test B: `WINEDEBUG=+volume,+file,+timestamp` on `steam.exe` and read the order of `GetDriveType`, `GetDiskFreeSpaceEx`, `CreateFile libraryfolder.vdf` after the `libraryfolders.vdf` read. If `libraryfolder.vdf` is never opened, the stall is before the marker read, in the directory or free-space work item.
2. **A work item is queued but never runs or never signals completion** (work-pool thread dead, blocked, or lost wake-up). Every wait here has an infinite timeout. One pool thread was seen in `GetLogicalDriveStringsA` and the rest idle.
   - Test: repeat the winedbg `bt` of all threads several times, 10 s apart. If the pool thread is in `GetLogicalDriveStringsA` every time, the call really blocks (look at its wineserver request: `WINEDEBUG=+server` filtered for `get_directory_entries` and `open_directory` by that thread id). If it moves, the list completes and the lost step is the wake-up of the job.
3. **`BYieldingNetworkAwareIsValidDirectory` path** (drive type 4): the item has a 3000 ms field but the surrounding yield uses -1 (0x59ea7d). If `GetDriveTypeA("D:\")` returns 4 on our build (for example from the device info of the host mount), the code takes this path instead of the plain file I/O job.
   - Test: Test A prints the drive type. Compare with the vendor build.
4. **Thread pool wake-up through something libinotify-related**: unlikely on this path (no change notification API used here), but the Steam client registers directory watches elsewhere (library folder refresh job `CRefreshLibraryFoldersJob`, vtable 0x147f920, not analysed). Test: `WINEDEBUG=+file` and look for `NtNotifyChangeDirectoryFile` / `ReadDirectoryChangesW` calls from the pool threads during the stall.
5. **Registry reads in the scan work item** (`HKCU\Software\Valve\Steam\Apps\<id>`): cannot be the cause of the missing "Loaded 0 apps C:" line, because the scan item for a folder with no apps does no registry read. Lowest rank. Test: `WINEDEBUG=+reg` around the stall.

## What I did not do

- Did not analyse `CRefreshLibraryFoldersJob`, the job manager's wait/resume code (0xe020a0, 0xe1b820, 0xe01f10) or the work-pool thread loop, which hypothesis 2 depends on. Ask agent 3 (architecture) if the thread-pool wake-up needs a closer look.
- Did not run Steam, Wine or winedbg; all findings are from static disassembly and the existing logs.
