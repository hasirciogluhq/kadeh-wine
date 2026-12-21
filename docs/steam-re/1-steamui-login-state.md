# SteamUI login / library-ready state machine

Static analysis only (capstone on `SteamUI.dll` and `steamclient64.dll`, client 1797451042). RVAs are image-relative. Statements marked "guess" are not proven by the disassembly.

## Short answer

The stall is not in SteamUI. SteamUI is waiting for a signal that `steamclient64.dll` sends only after its post-logon job finishes. That job is stuck in a 50 ms polling loop because one condition, printed as `I=1`, never clears. Our log shows `L=0,P=0,A=0,C=0,I=1`, so `I` is the only blocker.

`I` is the result of a virtual call (vtable slot 0x88) on an object embedded in the client user object at `user+0x3a10`. What that object is belongs to doc 2 (asked, see "Open items").

## Call chain

Success path, as seen in the good runs:

1. `steamclient64` `CClientJobPostLogon::Run` (RVA 0x612b80) runs after the logon success response.
2. It builds a 16-byte struct (builder 0x61e620) and posts it as internal callback id 0xf90b7 (`call 0x5cca30(user, 0xf90b7, &struct, 0x10, 0)`). It posts it whenever the struct changes, and once more at the end.
3. Wait loop (0x612c60..0x612ec5): one pass per 50 ms (`0xaede00(user, 0xc350)`, a job yield tagged "PostLogonProgress"; the unit is a guess, microseconds). The loop exits when all of these are clear:
   - `user[0x236c]` (L)
   - `user[0x236d]` (A) and `user[0x236e]` (P), unless `user[0x2378]` is set
   - `user[0x236f]` (C)
   - `I` = `(*(user+0x3a10))->vtable[0x88]()`
   The loop also ends if the user state `user[0x178]` leaves 4 (logged on).
4. After the loop: some account-type checks, `0x620d70` and `0x620b10` ("process compat data", error text "timed out waiting for compat manager"), then `job[0x18b] = 1` at 0x61303c and one more struct post. That post has byte 7 set. This is the "library ready" signal.
5. SteamUI receives callback 0xf90b7 in two handlers:
   - `CUserLoginController::OnPostLogonState` (0x795b20). It is registered in the controller constructor (0x791150) as the member at `this+0x38`, with id 0xf90b7.
   - A `CSteamDoc` handler (0x6cfed0), which runs when byte 7 is set (see below).
6. `CSteamDoc` handler 0x6cfed0, byte 7 set: copies byte 9 to `doc+0x188`, stores the steam id at `doc+0x13d` and the persona name at `doc+0x145`, then calls `0x6d0410` = `CSteamDoc::RefreshSubscriptionMetadata`, then `0x791c50`.
7. `0x6d0410` calls:
   - `0x6eb270` `CSteamUIAppController::BRefreshApplicationsInLibrary`. On failure it logs "failed to get apps to send to library".
   - `0x6d00d0` `CSteamDoc::RefreshPlatformData`. It loads the platform app (`0x6f5400(appctrl, 7, 1)`, app id 7 is a guess) and its "extended" section, then sets `doc+0x189 = 1`. This is "platform data loaded".
   - If either fails it logs "%s: failed to refresh platform data" (a tier0 `Warning`; it is not written to any Steam log file, so its absence from the logs proves nothing).
8. `0x791c50` (and the periodic tick 0x796130, same logic): if the login state is 4 and `doc+0x189` is set (global byte at 0x143b559 = CSteamDoc singleton 0x143b3d0 + 0x189), it calls `SetLoginState(this, 5 = Success, 1)` (0x7967e0). If `this+0x150` is set it first waits until an app count `appctrl[0xf00]->[0xf8] > 0` or a timer expires.

Failure path: the tick 0x796130 with `doc+0x189 == 0` only logs "Timed out waiting for library ready ... platform data not loaded, progress type %d %.0f%%" every `timeout` seconds. Offline (`this+0x15c`) it also calls `SetLoginState(1, 0x82)`. Online it only logs. That is exactly our log, so `doc+0x189` stays 0 because byte 7 is never sent.

## ELoginState (table at 0xfc3e48)

0 None, 1 WaitingForCredentials, 2 WaitingForNetwork, 3 WaitingForServerResponse, 4 WaitingForLibraryReady, 5 Success, 6 Quit.

`SetLoginState(this, state, result)` is 0x7967e0. It stores `this+0x158 = state`, `this+0x170 = result`, and logs "SetLoginState: %s - %s".

## Post-logon struct (callback 0xf90b7, 16 bytes)

Built at steamclient 0x61e620. "user" is `job[0x170]`.

| Byte | Log name | Source | Meaning |
| --- | --- | --- | --- |
| 0 | L | `user[0x236c]` | flag, must be clear (name unknown) |
| 1 | P | `user[0x236e]` | flag, must be clear |
| 2 | A | `user[0x236d]` | flag, must be clear |
| 3 | R | `job[0x189]` | set while a step between loop end and compat processing is pending (guess) |
| 4 | CM | `job[0x18a]` | not analysed |
| 5 | C | `user[0x236f]` | flag, must be clear |
| 6 | I | `(*(user+0x3a10))->vtable[0x88]()` | busy flag from an embedded object; our blocker |
| 7 | (not logged) | `job[0x18b]` | set once the wait loop and compat step are done: "library ready, start loading platform data" |
| 8 | (not logged) | `job[0x18c]` | set at the very end of Run (0x612ec5) |
| 9 | (not logged) | `user[0x178] == 4` | user is logged on |
| 10 | SKIP | elapsed time >= config seconds and `0xabe5a0(user)` | "give up waiting" hint; true only if L,A/P state and a progress ratio (`user[0x23c4]` vs `user[0x23c0]`) allow it |
| 12..15 | | `user[0x330]` | dword, not analysed |

What `OnPostLogonState` does with it: if the state is not 4 it logs "Ignoring post-logon callback". Otherwise: byte 7 set -> store the time at `this+0x184` and wait; byte 9 clear -> `SetLoginState(3, 3)`; byte 3 (R) set -> `this+0x178=2`, `this+0x17c=-1.0`, then `SendCallbacks` (0x7964f0); byte 10 copied to `this+0x180`. It never sets Success itself. The printed `I` is only a symptom of the wait.

Note: the earlier doc says byte 7 set means the controller keeps waiting. That is true for `OnPostLogonState`, but byte 7 is also the trigger for the `CSteamDoc` handler that loads the platform data and finishes the login.

## Windows APIs and interfaces on the path

Seen directly in the code above (SteamUI side):

- tier0: `Plat_FloatTime` (timeouts, float seconds), `Warning`, `ETWBegin`.
- Client interfaces by vtable slot: `0x5ebd70`, `0x5ebd90`, `0x5ebb90`, `0x5ebb80` (client engine accessors); user/steam id query (slot 0x50); persona name (slot 0x270); network state (slot 0x68, value 5 = "network problem"); `0x5ebd70` slot 0x6d8 after Success. The interface names behind these slots were not resolved.
- `CSteamUIAppController` loads app/package data (`0x6f61e0`, `0x6f5400`, `0x757b70`), so it reads the subscription data from `steamclient`, not from disk.

steamclient side (post-logon job):

- Job scheduler yield (`0xaede00` -> `0xe02190`): time, not an OS wait.
- Microsecond clock `0xe576c0` against config value `[0x1ab4680+0x7c]` seconds (SKIP timer).
- `user[0x3a10]` object: unknown. Doc 2 reports GetLogicalDrives (CWorkItemGetAvailableDriveList), registry reads under `HKCU\Software\Valve\Steam\Apps`, `appmanifest_*.acf` loading and a CloseHandle on `IPC:CSteamEngine` in the hung process (see doc 2).
- `0x620b10` / `0x620d70` (compat data): not analysed. They use a compat manager with a timeout (guess: Steam Play compatibility data, file based).

Nothing on the SteamUI side of this chain talks to the OS directly except time. All Wine-sensitive behaviour is in the `steamclient64` work that feeds `I`.

## Hypotheses, ranked

1. `I` stays 1 because the library/install-folder load never completes (best fit: content_log stops after "Loaded Steam library folders configuration", and the hung thread stack is in `GetLogicalDrives`). Which API fails is for doc 2 and doc 4. Test: in a hung run, attach winedbg and read the byte of `I` directly: `user` is `job[0x170]`, find with the `CClientJobPostLogon` object; simpler is the existing stack test, repeated 3 times 10 seconds apart to see whether the `GetLogicalDrives` frame changes (a hot loop) or is stuck.
2. A drive-list work item loops: it calls `GetLogicalDrives`, finds something it does not expect (for example the `\??` directory listing differs, `D:` mapped to a host directory) and retries. Test: `WINEDEBUG=+volume,+file` on both builds from login to the 5 s mark and compare the number and results of `GetLogicalDrives` / `GetDriveType` / `GetVolumeInformation` calls. A diff in the count means this is the loop.
3. The registry step (`HKCU\Software\Valve\Steam\Apps\<id>`) stalls or fails in our build. Test: `WINEDEBUG=+reg` filtered on `Valve\\Steam\\Apps`, compare with the vendor build.
4. Compat data step (`0x620b10`) is not reached or times out. Low probability: byte 7 would then also be missing, but `I` would not be the printed blocker. Test: in the hung run check whether the log field `I` ever drops (it never did in any hung log).
5. Our `get_directory_entries` answer for `\??` is slow rather than wrong (wineserver at 50% CPU). Test: `strace`-style sampling of wineserver, or time `GetLogicalDrives` in a tiny probe exe in the same prefix.

Ruled out by this analysis: SteamUI-side bugs and CEF (steamwebhelper) as the gate. SteamUI only reacts to the callback.

## The `I` object (from doc 2, not verified by me)

Doc 2 reports that `user+0x3a10` is `CUserAppManager` (RTTI vtable 0x147ed00, implements `IClientAppManager`) and that slot 0x88 is 0x59d5a0. It returns true (`I=1`) when any of these hold:

- the library folder count at `[0x1ac7418]+0x2170` is 0;
- a folder is mounted (byte +0x2c) and still flagged "needs scan" (byte +0x2d). The mount function 0x59e3d0 sets the flag, and 0x5b3fa0 clears it at 0x5b43a0 when the scan work item is queued;
- a lookup `0xe1fa90(engine+0x270, CUserAppManager+0x110)` is non-null.

It returns false only after the folders are mounted and populated. So `I=1` means the library-folder load (`LoadLibraryFolders` 0x5b2bb0, then populate 0x5b3fa0) has not finished. This fits content_log stopping after "Loaded Steam library folders configuration". Hypothesis 1 is therefore the working one; which mount step fails is for doc 2.

## Open items

- Which of the three `I` conditions holds in the hung run (doc 2 is still looking).
- Meaning of L, P, A, C (`user[0x236c..0x236f]`): they were clear in the hung run, so they were not needed for the diagnosis.
- Where `doc+0x189` would be cleared again (only one writer to 0x189 was found: 0x6d0313).

## Tools

Scripts and outputs: `/private/tmp/claude-501/s/928632184688/scratchpad/an/agent1/` (`lib.py` has the disassembler helpers; `sc_612b80.txt`, `sc_61e620.txt`, `ui_796130.txt`, `ui_791c50.txt`, `ui_6d00d0.txt`, `ui_6cff.txt` are the function dumps cited above).
