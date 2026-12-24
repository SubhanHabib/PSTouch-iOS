# PSTouch-iOS

PSTouch-iOS was called PortKit, and before that RecompGamepad; its save sync was the separate RecompSaves package. Saved settings keep their old `UserDefaults` keys (`RGP…`, `RecompSaves.…`), so players keep their choices after each rename.

Console-style touch controls, screen layouts and PS1, PS2 and PS3 style menus for game ports on iPhone, iPad, iPhone Duo and Mac. Any app can use it. The NFS PS1, PS2 and PS3 ports are the first users.

The package owns the D-pad arrows, button and stick placement, simultaneous touch tracking, and hit regions for accessibility. In portrait it gives the game and controller half the screen each. On a partially folded iPhone Duo it uses the active horizontal division to leave the hinge clear. In landscape the controls overlay the game. The launcher menus handle navigation, controller selection, import progress and the in-game overlay. The host app supplies the games and actions.

<p align="center">
  <img src="Pictures/racing-iphone-sideways.jpg" alt="Racing controls on an iPhone held sideways" width="640">
</p>
<p align="center">
  <img src="Pictures/racing-ipad-sideways.jpg" alt="Racing controls on an iPad held sideways" width="52%">
  <img src="Pictures/racing-fold-inside-upright.jpg" alt="Racing controls on an open foldable iPhone held upright" width="30%">
</p>

The racing controls on iPhone, iPad and an open foldable iPhone.

<p align="center">
  <img src="Pictures/ps1-menu-iphone-sideways.jpg" alt="PS1 menu on an iPhone held sideways" width="68%">
  <img src="Pictures/ps1-menu-fold-inside-upright.jpg" alt="PS1 menu on an open foldable iPhone held upright" width="26%">
</p>

<p align="center">
  <img src="Pictures/ps2-games-iphone-sideways.jpg" alt="PS2 menu on an iPhone held sideways" width="68%">
  <img src="Pictures/ps2-menu-fold-inside-upright.jpg" alt="PS2 menu on an open foldable iPhone held upright" width="26%">
</p>

<p align="center">
  <img src="Pictures/ps3-menu-iphone-sideways.jpg" alt="PS3 menu on an iPhone held sideways" width="68%">
  <img src="Pictures/ps3-menu-fold-inside-upright.jpg" alt="PS3 menu on an open foldable iPhone held upright" width="26%">
</p>

The PS1, PS2 and PS3 menus on iPhone and an open foldable iPhone. The game names are made up.

See [`Pictures`](Pictures/README.md) for every controller layout and menu on every screen.

| Product | What it gives you |
| --- | --- |
| `PSTouchCore` | Native touch controller view, screen layout and input conversion (Objective-C, usable from C and C++) |
| `PSTouchUI` | SwiftUI wrappers: `GameControllerSurface` and `TouchController` |
| `PSTouchLauncher` | PS1, PS2 and PS3 style libraries, launch transitions and in-game menus, plus a C bridge |
| `PSTouchSaves` | Cross-device saves through iCloud or a Files folder |
| `PSTouchSavesUI` | The launcher's "Sync saves" row |

See `ROADMAP.md` for planned work and `THIRD_PARTY_NOTICES.md` for the parts that are not MIT.

## Adding the package

With Swift Package Manager, add `https://github.com/SubhanHabib/PSTouch-iOS.git`. Pin a tagged version once one exists. You can also check the repository out beside your app and add it as a local package. The NFS PS1 and PS2 XcodeGen projects do that at `../PSTouch-iOS`.

## SwiftUI hosts

Use the `PSTouchUI` product for the views and `PSTouchCore` for native input conversions.

```swift
GameControllerSurface {
    gameDisplay.aspectRatio(4.0 / 3.0, contentMode: .fit)
} controls: { separate in
    TouchController(separatePanel: separate, inactive: menuOpen,
                    onInput: updateGamepad, onMenu: openMenu)
}
```

The host supplies the game view, its aspect ratio and the menu action. Touch callbacks provide a 16-bit libretro button mask and four signed axes in left-X, left-Y, right-X, right-Y order. Up is negative. PS1 consumes this directly. PS2 and PS3 call `RGPPlayStationButtons` and `RGPPlayStationAxis` for their digital masks and unsigned axes centered at 128. The optional `labels` dictionary lets a game name controls for VoiceOver.

## Touch layouts

The controller has three layouts. Players pick one from the launcher settings (the default for every game) or from a game's own menu (just that game).

| Layout | Arrangement |
| --- | --- |
| PlayStation (default) | D-pad above the left stick, face buttons with the right stick beside them. This is the original look. |
| Xbox-style | Left stick above the D-pad. The right stick sits below and to the left of the face buttons. Face buttons keep their PlayStation shapes. |
| Racing | A long accelerator and a short brake pedal on the right, steering on the left (stick by default; wheel, slider or arrows). Nitro and e-brake sit over the pedals, gear paddles in the top corners, and camera, look back and the extra button in a column beside the brake. Select, the menu icon and Start are always top middle. A small D-pad with accept and back stays for menus. |

The package owns the layouts, the saved choice, the menu row and the racing maps. A host passes only the game's id and adds one menu row:

```swift
@ObservedObject var layouts = TouchLayouts.shared   // redraws the menu row after a change
TouchController(separatePanel: separate, title: gameID, sticks: true,
                onInput: updateGamepad, onMenu: openMenu)
// The game's own menu:
rows.append(.touchControls(title: gameID))
// The launcher settings (the default for every game):
rows.append(.touchControls(title: nil, group: "System"))
```

The controller shows the game's saved layout and changes as soon as a menu row changes it. Pass `layout:` only to force one arrangement, as `Tools/TouchPreview` does.

UIKit hosts call `followSavedLayoutForTitle:` on `RGPControllerView` and build a row from `RGPTouchLayoutMenuTitle`, `RGPTouchLayoutDetail`, `RGPTouchLayoutMenuHint` and `RGPTouchLayoutMenuIcon`. A tap calls `RGPTouchLayoutMenuSelect` with the game id, or nil for the default. Setting `touchLayout` directly stops following. Every change posts `RGPTouchLayoutDidChangeNotification`.

The choice is saved in `UserDefaults`: `RGPTouchLayout` holds the default and `RGPTouchLayout.<title>` holds a game's own choice. Values are `playstation`, `xbox` and `racing`. A game with no choice of its own follows the default. In a game, the row cycles Default, then the two other layouts.

`sticks: false` hides both sticks with L3 and R3. Use it for digital-only PS1 games. In those games a free touch does nothing.

### Racing buttons for each game

Each game has one row in `Sources/PSTouchCore/RacingControls.m`. A row lists the PlayStation button for gas, brake, e-brake, nitro, camera, look back, gear up, gear down, an extra button, pause, and menu accept and back. To change a control, edit its column. A 0 leaves that control off the screen. A row matches a PS1 module id or a PS2/PS3 serial, ignoring case and punctuation. Games without a row get Cross for gas, Square for brake and D-pad steering.

Gas is not the same button everywhere. The PS1 and PS2 games use Cross for gas and Square for brake. The PS3 games use R2 and L2.

Shape buttons are never on the left, as on a real controller. If the player moves gear down to a shape button, it leaves the top-left corner for the column beside the brake.

### Racing settings

The player sets these in the launcher (every game) or a game's menu (that game). Each is saved in `UserDefaults` under the key, or `<key>.<title>` for one game:

| Setting | Key | Values |
| --- | --- | --- |
| Steering | `RGPRacingSteering` | `stick` (default), `wheel`, `slider`, `arrows` |
| Steering sends | `RGPRacingSteerOutput` | `game` (the row's choice), `stick`, `dpad` |
| Size | `RGPRacingSize` | percent: 90, 100, 115 |
| Opacity | `RGPRacingOpacity` | percent: 50, 70, 85 (default), 100 |
| Button tags | `RGPRacingTags` | on by default: each control shows its button, e.g. R2 |
| One per control | `RGPRacingButton.gas`, `.brake`, `.handbrake`, `.nitro`, `.camera`, `.lookBack`, `.gearUp`, `.gearDown`, `.extra` | any button (`cross`, `r2`, `up`, …) or `off` |

The wheel turns a quarter turn to full lock and springs back on release. Holding both arrows steers straight. Pause, accept and back always follow the game's row. The layout redraws as soon as a setting changes.

### Analog pedals

The pedals press harder the higher the finger is. A touch at the bottom is a light 10 %. The amount rises to full at 85 % of the pedal's height and stays full above that. Sliding up or down changes it while held. A faint white fill (10 % opacity) rises inside each pedal to show the amount.

The amount reaches the game through `onPressure`, called right after `onInput`. It passes 16 values (0–255) in libretro bit order: a pedal sends its amount, every other held button 255. `RGPPlayStationPressure` reorders them into PlayStation bit order, the same way `RGPPlayStationButtons` does for the bits.

- PS3: the app passes L2 and R2 to the runtime's `ps3recomp_pad_set_touch_triggers`, so the game reads analog triggers.
- PS1 and PS2: the pedals stay on or off, because the games read them as digital buttons. Without `onPressure`, the fill shows full while a pedal is held.

The rows come from each game's default controls:

| Game | Source | Confidence |
| --- | --- | --- |
| High Stakes (PS1) | Game manual, gamesdatabase.org; GameFAQs FAQ 4957 for gears | High |
| Hot Pursuit 2 (PS2) | Game manual, archive.org | High |
| Underground, Underground 2, Most Wanted (PS2) | Game manuals, gamesdatabase.org | High |
| Most Wanted 2012 (PS3) | EA's PS3 manual | High |
| Hot Pursuit 2010 (PS3) | GameFAQs FAQ 61457, StrategyWiki | High |
| Rivals (PS3) | gamepressure.com guide | Medium-high |
| Shift (PS3) | GameFAQs FAQ 57961 | Medium-high |
| ProStreet (PS3) | GameFAQs FAQ 51267 | Medium |
| Carbon, Undercover (PS3) | Only R2 gas is confirmed | Low: gas, brake and pause only |

### Previewing the layouts

`Tools/TouchPreview` is a small iOS app that shows the controller over a placeholder. It runs no game. Generate the project with `xcodegen generate --spec Tools/TouchPreview/project.yml`, then build the `TouchPreview` scheme for a simulator. Environment variables pick what it shows: `TOUCH_LAYOUT` (`playstation`, `xbox`, `racing`), `TOUCH_TITLE` (a module id or serial), `TOUCH_STICKS=0`, `TOUCH_PORTRAIT=1` and `TOUCH_STEERING` (`stick`, `wheel`, `slider`, `arrows`). With `simctl launch`, prefix each with `SIMCTL_CHILD_`. The Menu button cycles the layout.

## iPhone as the Apple TV controller

"Controller for Apple TV" in the launcher's Controls (iPhone and iPad) turns the phone into the pad for a game on an Apple TV. It's a mode of each app, not a separate app, so it uses no extra install slot. The phone shows the game's touch controller full screen, analog pedals included. A small line at the bottom shows the TV's name, the links in use, the round trip and any lost packets. The Menu button asks to stop.

How it works (`PhonePadLink.swift`):

- The phone sends the whole pad state in a 32-byte packet as soon as anything changes, and at least every 8 ms (120 Hz), on every link it has (`PhonePad.Link`). By default that is Wi-Fi plus Bluetooth:
  - `wifi`: UDP through the router. The TV advertises `_nfspad._udp` with Bonjour and the phone picks the first TV it finds. Packets use the Wi-Fi voice queue.
  - `direct`: UDP over direct Wi-Fi between the two devices (AWDL), no router. Off by default: it never connected on its own, and alongside Wi-Fi its packets arrived about 340 ms late.
  - `bluetooth`: Bluetooth LE. The phone is a peripheral that notifies a packet at most every 30 ms (`PHONEPAD_BT_MS`); the TV is a central. Every 8 ms, packets queued in the Bluetooth stack and 41 % were lost. The phone asks for the shortest connection interval. The TV stops scanning while a phone is connected, so one phone at a time uses Bluetooth.
- Each packet carries the phone's random id and a sequence number. The TV applies the first copy to arrive, drops later copies and older packets, and counts the gaps. It sends each packet back on the link it came by. The echo gives the phone the round trip per link, and carries the game on screen, so the phone switches to that game's layout and racing buttons.
- Each phone becomes a virtual `GCController` (`GCController.withExtendedGamepad()`). Cross is A, Circle B, Square X, Triangle Y, Start Menu, Select Options. L2 and R2 carry the pedal pressure as trigger values. The phone is announced with `.GCControllerDidConnect` and dropped after 1.5 s of silence. After each change the gamepad's `valueChangedHandler` runs on the controller's `handlerQueue`, for hosts that use handlers.

A host needs three lines:

```swift
PhonePad.prepare()                                      // once at launch; listens on Apple TV
let pad = PhonePad.controllers().compactMap(\.extendedGamepad).first   // instead of GCController.controllers()
PhonePad.title = game.id                                // while a game is on screen, nil after
```

Real controllers come first in `PhonePad.controllers()`, so a connected pad wins. iOS apps need `NSLocalNetworkUsageDescription` and `NSBonjourServices` (`_nfspad._udp`) in Info.plist; without the Bonjour key the launcher leaves the row out. Bluetooth is used only when the app (iOS and tvOS) has `NSBluetoothAlwaysUsageDescription`. The first time, iOS asks the player to allow the local network and Bluetooth. `PHONEPAD_LINKS=wifi,direct,bluetooth` picks the links on either side.

Measured on 3 Dec, with an iPad Pro M4 and an iPhone 16 Pro on home Wi-Fi and a Mac standing in for the TV (two 30 s runs each). The figure is how much of the time the TV's newest input was over 50 ms old:

| Phone links | iPad | iPhone |
| --- | --- | --- |
| Wi-Fi | 8.6 % | 6.6 % |
| Wi-Fi + Bluetooth (default) | 2.8 % | 1.7 % |
| Wi-Fi + direct + Bluetooth | 3.7 % | 1.2 % |
| Bluetooth | 25 % | 18 % |

`Tools/PhonePadHarness` tests and measures the links without a game: `check` (packet and gamepad mapping), `loopback` (two links, one phone), `receive` (a TV: lost and late inputs per link and for the first copy, also in the tvOS Simulator with `simctl spawn`) and `send`. The simulator has no Bluetooth; `make-app.sh` wraps the harness in a Mac app that can use it, and registers it with LaunchServices, without which macOS blocks its local network traffic without asking. On a phone, launching the app with `PHONEPAD_SCRIPT=20` runs a 20 s timed test against the first TV and writes `Documents/phonepad-script.json`. In the simulator, `TOUCH_PHONEPAD=1` opens the mode in `Tools/TouchPreview`.

## UIKit and CMake hosts

Use `add_subdirectory("../PSTouch-iOS" PSTouch-iOS)`, link `PSTouchCore`, and import `PSTouchCore.h`. In the enclosing view's layout pass, `RGPLayoutForView` supplies the game frame, controller frame and separate-panel flag. Place an `RGPControllerView` in the controller frame and set `separatePanel` from the flag. The PS3 launcher uses this path with its existing Metal surface.

## Libraries, launch transitions and in-game menus

Add the `PSTouchLauncher` product to the host. Set the generation once for each screen and supply actions using stable identifiers. Rows in the same group appear together. The launcher handles navigation, controller selection, import progress, Reduce Motion and the transition into the game. The host supplies disc metadata and performs imports, settings changes and game execution.

```swift
ConsoleLauncher(.ps2, items: [
    LauncherItem("play", disc.title, playable: true) { player.play(disc) },
    LauncherItem("import", "Choose disc image", icon: "opticaldiscdrive") { picking = true }
])
```

Pass `menu: true` with the current game's actions to present the matching overlay. Objective-C++ hosts can use the C bridge in `include/PSTouchLauncher.h`. The PS3 app uses that bridge on iOS and macOS.

All three menus are drawn in Swift, with no web views and no bundled pictures. The PS2 menu follows the layout, colours and motion of [ps2ui](https://github.com/t1mdurden/ps2ui/tree/5de03578b2d8c525c7598cc11e2fa1730589ccfa). The PS3 menu draws its own icons in code and its wave with Metal. They work in portrait and landscape and at iPad size, and take swipes, the back swipe from the left edge, keyboards and controllers. Apple TV shows every console as one list, which the remote drives.

An app that includes the package must also include the text of `THIRD_PARTY_NOTICES.md`.

### Disc art

Give a game's row its disc and the menu shows the picture on it, redrawn in the menu's style:

```swift
LauncherItem(game.id, "Play " + game.title, playable: true) { play(game) }.picture(from: gameFolder)
```

The disc is an image file (`.iso`, `.cso`, `.bin`), an unpacked PS3 game, or a folder with an image or a `.cue` in it. Objective-C hosts put the path in the row as `disc`. The package reads and draws the picture on the device the first time, then keeps it in the app's caches under the row's id, so use an id that stays the same for that game. The app ships no game art. A disc with no picture the package can read shows the menu's own icon.

`DiscArt.icon` and `RGPDiscArt` return the same picture for use elsewhere. A picture set as `LauncherItem.artwork` replaces the disc's.

## Game settings menu

Declare each setting once with `GameSettings.shared` (`RGPGameSettings` in Objective-C). The same rows then appear in the launcher before a game and in the pause menu during one. Touch controls and performance stats are built in, so every app gets them with no extra code.

```swift
let scale = GameSetting(key: "renderScale", title: "Render resolution",
                        values: [1, 2, 3], labels: ["1×", "2×", "3×"], defaultValue: 2)
scale.didChange = { value, _ in renderer.scale = value as? Int ?? 2 }   // apply it now
GameSettings.shared.add(scale)

rows += LauncherItem.settings(title: nil, inGame: false)                  // launcher
ConsoleLauncher(.ps1, title: game.title, items:                            // pause menu
    [.returnToGame { menu = false }]
    + LauncherItem.settings(title: game.id, inGame: true)
    + [.quitGame { menu = false; library.stop() }], menu: true)
```

- Each value is saved in `UserDefaults` under the setting's key, so `@AppStorage` and existing readers keep working.
- `perGame = true` lets each game keep its own choice under `key.<game id>`. In a game the list starts with "Default (…)", which follows the launcher's choice.
- `group` sets the tab (default "Graphics"). Host settings come first, then the built-in ones.
- `visible`, `note` and `didChange` are optional blocks. `inLauncher` and `inGame` hide a row in one place.
- Every change posts `RGPGameSettingsDidChangeNotification` with the key, and the game id for a per-game choice.
- Observe `SettingsMenu.shared` in the view that builds the rows so they redraw after a change.

A tap moves to the next choice. The menus also offer the full list for a row with `values` and send the picked index. UIKit hosts can send `rowsForTitle:inGame:` rows to `RGPCreateLauncher` and pass each returned action to `handleAction:title:inGame:`.

## Performance stats

`PerformanceStats()` (SwiftUI) or `RGPStatsView` (UIKit, AppKit) shows small text in the top-left corner: fps, the worst frame gap, game frames, GPU time, CPU, memory, heat and a line the host sets. Touches pass through it. Store the on/off switch under `PerformanceStats.settingKey` (`RGPPerformanceStatsKey`) so every app uses the same Bool.

The host reports from its render code. Call `countWhenShown(drawable)` (`RGPPerfCountWhenShown`) before presenting, `gameFrame(drawn:)` after each game frame, `gpuTime(_:)` from the command buffer's completed handler, and `setDetail(_:)` when the render size or upscaler changes. While no stats view is on screen, `countWhenShown` does nothing.

## Cross-device saves

Before a game starts, `PSTouchSaveSync.prepare` brings in newer saves from another device. While it runs
(`watch`, every 90 s) and when it stops (`stopWatching`), `push` sends this device's saves out. Resuming means
from the last in-game save; the game's own save files move, not a memory snapshot.

Where saves go, depending on how the app was signed:

| Store | Works for | Needs |
|---|---|---|
| iCloud (CloudKit, private database) | builds signed by a team that owns the container | `PSTouchCloudKitContainer` in Info.plist plus the iCloud entitlement |
| A folder picked in the Files app | every sideloaded iPhone/iPad/Mac build, free Apple IDs included | nothing; pick a folder in iCloud Drive (or Google Drive, Dropbox) |

Apple TV has no Files app, so a re-signed TV build syncs only through CloudKit or a nearby iPhone/iPad (to come).

When both devices changed the same game since the last sync, `prepare` returns `.conflict` and nothing is
replaced until the player picks a side (`resolve`). Replaced saves are kept under `Save backups/<game>` (newest 3).

Swift hosts add the `PSTouchSaves` product, plus `PSTouchSavesUI` for the launcher row. CMake hosts get the
`PSTouchSaves` library and `PSTouchSaves-Swift.h` from `add_subdirectory`. `swift test` covers two devices sharing one folder.

## Verification

Run these commands from this directory on macOS with Xcode 27.2.

```sh
swift test
xcrun clang -fobjc-arc -framework AppKit -framework QuartzCore \
    -I Sources/PSTouchCore/include Tests/ControllerContacts.m \
    Sources/PSTouchCore/*.m -o /tmp/pstouch-contacts
/tmp/pstouch-contacts
```

The native touch view began as the author's inFAMOUSreborn iOS controller at `7da6c1e3`. The NFS PS1 implementation at `694ab95` added vector arrows, Mac support and the portrait/Duo layout.

## License

MIT, see `LICENSE`. The exceptions are listed in `THIRD_PARTY_NOTICES.md`. The photo in `Pictures` is under the Unsplash License.
