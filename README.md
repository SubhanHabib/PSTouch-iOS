# RecompSaves

Cross-device saves for the NFS ports (PS1, PS2, PS3) on iPhone, iPad, Apple TV and Mac.

Before a game starts, `RecompSaveSync.prepare` brings in newer saves from another device. While it runs
(`watch`, every 90 s) and when it stops (`stopWatching`), `push` sends this device's saves out. Resuming means
from the last in-game save; the game's own save files move, not a memory snapshot.

Where saves go, depending on how the app was signed:

| Store | Works for | Needs |
|---|---|---|
| iCloud (CloudKit, private database) | builds signed by a team that owns the container | `RecompCloudKitContainer` in Info.plist plus the iCloud entitlement |
| A folder picked in the Files app | every sideloaded iPhone/iPad/Mac build, free Apple IDs included | nothing; pick a folder in iCloud Drive (or Google Drive, Dropbox) |

Apple TV has no Files app, so a re-signed TV build syncs only through CloudKit or a nearby iPhone/iPad (to come).

When both devices changed the same game since the last sync, `prepare` returns `.conflict` and nothing is
replaced until the player picks a side (`resolve`). Replaced saves are kept under `Save backups/<game>` (newest 3).

Build: Swift package (PS1, PS2 via XcodeGen) or `add_subdirectory` (PS3 CMake; gives `RecompSaves-Swift.h`).
Test: `swift test` (two devices sharing one folder).
