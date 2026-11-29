# RecompGamepad

Shared Apple touch controls for NFS PS1, PS2 and PS3. The package owns the D-pad arrows, button and stick placement, simultaneous touch tracking, and hit regions for accessibility. In portrait it gives the game and controller half the screen each. On a partially folded iPhone Duo it uses the active horizontal division to leave the hinge clear. In landscape the controls overlay the game.

## SwiftUI hosts

Keep this checkout beside the launcher repositories. The PS1 and PS2 XcodeGen projects import it as a local Swift package. Use the `RecompGamepadUI` product for the views and `RecompGamepadCore` for native input conversions.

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

## Verification

Run these commands from this directory on macOS with Xcode 27.2.

```sh
swift test
xcrun clang -fobjc-arc -framework AppKit -framework QuartzCore \
    -I Sources/RecompGamepadCore/include Tests/ControllerContacts.m \
    Sources/RecompGamepadCore/ControllerView.m -o /tmp/recomp-gamepad-contacts
/tmp/recomp-gamepad-contacts
```

The native touch view originated in the inFAMOUSreborn iOS controller at `7da6c1e3`. The PS1 implementation at `694ab95` added vector arrows, Mac support and the portrait/Duo layout.
