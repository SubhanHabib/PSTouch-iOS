# Roadmap

The goal is one package that any iPhone, iPad or Mac game port can use to get console-style controls and menus, so each app doesn't rebuild them. Apps get improvements by moving to a newer version of the package.

## 1. Touch navigation in every menu (PS1, PS2 and PS3 styles)

- Swipe up and down to move through a list, and left and right to move between categories or items.
- Use the same feel as an iOS scroll view: the list keeps moving after a flick, slows down naturally and bounces at either end.
- When the movement stops, the list snaps to the nearest item, so one item is always selected.
- Tap an item to open it. The D-pad, the sticks and a connected controller keep working and move the same selection.
- Respect Reduce Motion with short fades in place of long glides.

## 2. Better XMB animations

- Smooth, eased movement up, down, left and right between items and categories. The current transitions feel stiff.
- Animate the selected item's zoom, label fade and icon spacing together, like the original console menu.
- The menu is drawn in Swift with our own icons and wave, so this is all in `PS3Menu.swift`.

## 3. In-game overlay menu

At the moment the overlay only offers **Return to game**. It should also offer:

- Display: render scale or resolution, upscaler, aspect and other picture options the game supports.
- Controls: button mapping, stick dead zone, and touch control size and opacity. The touch layout choice (PlayStation, Xbox-style, Racing) is done.
- Game-specific items that the host app supplies, such as a frame-rate mode, memory card or save options.
- Return to game and Quit to library.

The host app lists the options and handles each change. The package draws them in the matching PS1, PS2 or PS3 style and handles navigation.

## 4. Controller remapping in every menu

- Remap the buttons for physical controllers and the touch controller, from the XMB, the PS2 menu and the PS1 menu.
- Edit the touch layout: move, resize and hide buttons, with portrait and iPhone Duo fold layouts kept separate.
- Save mappings for each game, with a reset to default.
- The layout editor opens from the pause menu. The game stays paused behind the controls: drag a button to move it, pinch to resize it, tap to hide or show it, then Done or Reset. Buttons stay inside the safe area and can't overlap.

## 5. Tilt steering

- A fifth steering choice in the racing layout, next to stick, slider, wheel and arrows: tilt the device to steer.
- The angle the player holds when the race starts or resumes is the centre, with a button to set it again.
- Settings for sensitivity, a small dead zone and reversed direction, saved for each game.
- Drives the left stick. Games that only take the D-pad get left and right presses.
- Works sideways both ways round, and stops when the game is paused or a controller is connected.

## 6. Before the repository goes public

- The unlicensed PS3 menu files are gone from the package but are still in its git history. Publish without that history, or remove them from it first.
- Check that no Sony system assets, sounds or fonts are included.
- Tag a first version, for example `0.1.0`.
- Move the NFS ports from the sibling folder (`../PSTouch-iOS`) to the tagged GitHub URL.

## Working on this repository

The NFS PS1, PS2 and PS3 ports currently build against this folder directly at `../PSTouch-iOS`. A change here takes effect in their next build. Do UI work on a branch or in a separate clone, and merge it once the ports still build.
