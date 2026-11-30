# RecompGamepad

Console-style touch controls, screen layouts and PS1, PS2 and PS3 style menus for game ports on iPhone, iPad, iPhone Duo and Mac. Any app can use it. The NFS PS1, PS2 and PS3 ports are the first users.

The package owns the D-pad arrows, button and stick placement, simultaneous touch tracking, and hit regions for accessibility. In portrait it gives the game and controller half the screen each. On a partially folded iPhone Duo it uses the active horizontal division to leave the hinge clear. In landscape the controls overlay the game. The launcher menus handle navigation, controller selection, import progress and the in-game overlay. The host app supplies the games and actions.

| Product | What it gives you |
| --- | --- |
| `RecompGamepadCore` | Native touch controller view, screen layout and input conversion (Objective-C, usable from C and C++) |
| `RecompGamepadUI` | SwiftUI wrappers: `GameControllerSurface` and `TouchController` |
| `RecompLauncherUI` | PS1, PS2 and PS3 style libraries, launch transitions and in-game menus, plus a C bridge |

See `ROADMAP.md` for planned work and `THIRD_PARTY_NOTICES.md` for the parts that are not MIT.

## Adding the package

With Swift Package Manager, add `https://github.com/SubhanHabib/RecompGamepad.git`. Pin a tagged version once one exists. You can also check the repository out beside your app and add it as a local package. The NFS PS1 and PS2 XcodeGen projects do that at `../RecompGamepad`.

## SwiftUI hosts

Use the `RecompGamepadUI` product for the views and `RecompGamepadCore` for native input conversions.

```swift
GameControllerSurface {
    gameDisplay.aspectRatio(4.0 / 3.0, contentMode: .fit)
} controls: { separate in
    TouchController(separatePanel: separate, inactive: menuOpen,
                    onInput: updateGamepad, onMenu: openMenu)
}
```

The host supplies the game view, its aspect ratio and the menu action. Touch callbacks provide a 16-bit libretro button mask and four signed axes in left-X, left-Y, right-X, right-Y order. Up is negative. PS1 consumes this directly. PS2 and PS3 call `RGPPlayStationButtons` and `RGPPlayStationAxis` for their digital masks and unsigned axes centered at 128. The optional `labels` dictionary lets a game name controls for VoiceOver.

## UIKit and CMake hosts

Use `add_subdirectory("../RecompGamepad" RecompGamepad)`, link `RecompGamepadCore`, and import `RecompGamepadCore.h`. In the enclosing view's layout pass, `RGPLayoutForView` supplies the game frame, controller frame and separate-panel flag. Place an `RGPControllerView` in the controller frame and set `separatePanel` from the flag. The PS3 launcher uses this path with its existing Metal surface.

## Libraries, launch transitions and in-game menus

Add the `RecompLauncherUI` product to the host. Set the generation once for each screen and supply actions using stable identifiers. Rows in the same group appear together. The launcher handles navigation, controller selection, import progress, Reduce Motion and the transition into the game. The host supplies disc metadata and performs imports, settings changes and game execution.

```swift
ConsoleLauncher(.ps2, items: [
    LauncherItem("play", disc.title, playable: true) { player.play(disc) },
    LauncherItem("import", "Choose disc image", icon: "opticaldiscdrive") { picking = true }
])
```

Pass `menu: true` with the current game's actions to present the matching overlay. Objective-C++ hosts can use the C bridge in `include/RecompLauncher.h`. The PS3 app uses that bridge on iOS and macOS.

The PS2 host runs the actual ps2ui BootScreen, MainMenu, SystemConfiguration and VersionInformation components, plus an app-specific Browser built from its Disc, Cube, IconTile and HintBar components. The shared package contains the compiled offline assets and upstream notices. To regenerate them, run `npm ci && npm run build` in `Tools/PS2Dashboard`. The build script pins [ps2ui](https://github.com/t1mdurden/ps2ui/tree/5de03578b2d8c525c7598cc11e2fa1730589ccfa).

The PS3 host uses the stylesheet, category icons and wave video from [xmb-on-web](https://github.com/menonparik/xmb-on-web/tree/c0f45bd8b78b097e068b9d928e42d3e4201695a3). The local adapter (`host.js`, `host.css`) maps the XMB to installed games, imports and graphics settings. That upstream snapshot has no license file, so its files are placeholders and will be replaced before the repository is public. Both dashboards work offline and receive game metadata through WebKit.

## Performance stats

`PerformanceStats()` (SwiftUI) or `RGPStatsView` (UIKit, AppKit) shows small text in the top-left corner: fps, the worst frame gap, game frames, GPU time, CPU, memory, heat and a line the host sets. Touches pass through it. Store the on/off switch under `PerformanceStats.settingKey` (`RGPPerformanceStatsKey`) so every app uses the same Bool.

The host reports from its render code. Call `countWhenShown(drawable)` (`RGPPerfCountWhenShown`) before presenting, `gameFrame(drawn:)` after each game frame, `gpuTime(_:)` from the command buffer's completed handler, and `setDetail(_:)` when the render size or upscaler changes. While no stats view is on screen, `countWhenShown` does nothing.

## Verification

Run these commands from this directory on macOS with Xcode 27.2.

```sh
swift test
xcrun clang -fobjc-arc -framework AppKit -framework QuartzCore \
    -I Sources/RecompGamepadCore/include Tests/ControllerContacts.m \
    Sources/RecompGamepadCore/ControllerView.m -o /tmp/recomp-gamepad-contacts
/tmp/recomp-gamepad-contacts
```

The native touch view began as the author's inFAMOUSreborn iOS controller at `7da6c1e3`. The NFS PS1 implementation at `694ab95` added vector arrows, Mac support and the portrait/Duo layout.

## License

MIT, see `LICENSE`. The exceptions are listed in `THIRD_PARTY_NOTICES.md`.
