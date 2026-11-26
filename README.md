# quickboard

A lightweight macOS menu bar app that keeps your clipboard history. Click the icon in the menu bar, search or pick something you copied earlier, and it goes straight back onto your clipboard. No more Spotlight plus ⌘4 to dig up an old copy.

<!-- Add a screenshot here: ![quickboard screenshot](docs/screenshot.png) -->

## Features

- Lives in the menu bar, with no Dock icon
- Remembers the last 100 text items you copied
- Search box to filter your history
- Click an item to copy it back to the clipboard
- Hover an item to delete it, or use **Clear All**
- Duplicates are merged and moved to the top
- History is saved to disk, so it survives restarts
- Skips items that password managers mark as concealed or transient
- Everything stays on your Mac. Nothing is sent anywhere.

## Requirements

- macOS 13 (Ventura) or later
- Xcode, to build from source

## Build from source

1. Open Xcode and create a new project: **macOS → App**, with **SwiftUI** as the interface and **Swift** as the language. Name it `quickboard`.
2. Delete the template's default `App` and `ContentView` files.
3. Add these three files to the project:
   - `ClipMenuApp.swift`: app entry point and the `MenuBarExtra`
   - `ClipboardStore.swift`: clipboard polling, history and persistence
   - `ContentView.swift`: the popup UI
4. Select the **quickboard** target (not the project), open **Info**, and add the key `Application is agent (UIElement)` set to `YES`. This hides the Dock icon.
5. Optionally, add an app icon by dragging an `AppIcon.appiconset` into `Assets.xcassets`.
6. Press **Run** (⌘R). A clipboard icon appears in the menu bar and feel free to close the xcode.

## Usage

| Action | How |
| --- | --- |
| Open history | Click the clipboard icon in the menu bar |
| Copy an item again | Click it |
| Search | Type in the search box |
| Delete one item | Hover it and click the ✕ |
| Clear everything | **Clear All** at the bottom |
| Quit | **Quit** at the bottom, or ⌘Q while the popup is open |

## How it works

macOS has no notification for "the clipboard changed", so quickboard checks `NSPasteboard.general.changeCount` every 0.5 seconds. That is a cheap integer comparison. When it changes, the new text is added to the history.

History is stored as JSON at:

```
~/Library/Application Support/ClipMenu/history.json
```

Delete that file to reset your history by hand.

## Privacy

- Clipboard contents are stored **unencrypted** in the file above. Treat it like any other plain-text file on your Mac.
- Items flagged `org.nspasteboard.ConcealedType` or `org.nspasteboard.TransientType` (used by most password managers) are never saved.
- Not every app sets those flags, so avoid copying secrets you wouldn't want written to disk.
- Recent versions of macOS may ask you to allow clipboard access for apps that read it in the background. If history stays empty, check **System Settings → Privacy & Security**.
**No Dock icon is expected, but one shows up.**
The `Application is agent (UIElement)` key is missing from the target's Info settings.

**Nothing appears in the history.**
Check the clipboard-access permission mentioned under Privacy, and note that only text is captured for now.

## Limitations and ideas

- Text only. Images and files are not captured yet.
- Possible next steps: a global hotkey, image and file support, pinned items, and launch at login.
