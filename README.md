# Snapmark

A small macOS menu bar screenshot tool: drag to select an area, then draw on it with a marker,
add arrows, boxes and step numbers, blur out parts of it, and add resizable text in any installed font.

## Build and run

Needs macOS 14 or later and the Xcode Command Line Tools (no Xcode). The app is universal: it
runs on Apple silicon and Intel Macs.

```bash
./build.sh                 # builds build/Snapmark.app
open build/Snapmark.app    # or copy it to ~/Applications first
```

The first capture asks for Screen Recording permission. Turn Snapmark on in System Settings >
Privacy & Security > Screen & System Audio Recording, then quit and reopen it. The app is signed
ad hoc, so each rebuild counts as a new app: remove the old entry and allow it again.

The app runs in the App Sandbox (`Resources/Snapmark.entitlements`), as the Mac App Store
requires, so this build behaves like the store one.

### Sharing it: Mac App Store or direct download

`Snapmark.xcodeproj` builds the same sources, signed with an Apple Developer account. It needs
Xcode, signed in to the account (Xcode > Settings > Accounts).

1. Create `Signing.local.xcconfig` next to `Signing.xcconfig` with the app's bundle ID and the
   account's team ID (see the comment in `Signing.xcconfig`). It is not kept in git.
2. Open `Snapmark.xcodeproj` and choose Product > Archive.
3. In the Organizer, choose Distribute App, then:
   - **App Store Connect** to upload to the Mac App Store. The app record must exist in App
     Store Connect first, with the same bundle ID.
   - **Direct Distribution** for a copy signed with a Developer ID and notarised by Apple, to
     share as a download outside the store.

Xcode creates the certificates and provisioning profile it needs. Raise the build number
(`CURRENT_PROJECT_VERSION` in the target's build settings) for every upload.

Without the Xcode window, `Scripts/package-appstore.sh` builds `build/Snapmark.pkg`, signed for
the store, to upload with the Transporter app. It needs an Apple Distribution and a Mac Installer
Distribution certificate in the keychain, and a Mac App Store provisioning profile for the app's
bundle ID:

```bash
BUNDLE_ID=com.example.snapmark TEAM_ID=ABCDE12345 PROFILE=~/Downloads/Snapmark.provisionprofile Scripts/package-appstore.sh
```

Add `VERSION=1.1` to set the version shown in the store, and `BUILD_NUMBER=2` (it must go up
with every upload).

## Use

### Capture

- **Area:** Cmd+Shift+2, or the camera icon in the menu bar > Capture Area. Drag a rectangle.
- **Window:** camera icon > Capture Window, or press Space while choosing an area. The window
  under the pointer lights up; click to take it. It is taken as it shows on screen, so anything
  lying over it is in the picture too.
- **Full screen:** camera icon > Capture Full Screen, or press Return while choosing an area.
  It takes the screen the pointer is on.
- Esc or right-click cancels.
- **Change the shortcut:** camera icon > Change Shortcut..., then press the keys you want (at
  least two of Control, Option, Shift and Command, plus a key). It is remembered between launches.
- **Start at login:** camera icon > Start at Login. It is off until you turn it on, and also
  shows in System Settings > General > Login Items.

### Mark up

The toolbar shows the tools as icons; hover over one for its name and key.

- **Select (V):** click a text box to select it, drag to move, double-click to edit, Delete to
  remove. Marker lines, arrows, rectangles and step numbers work the same way: click one to
  select it, drag to move it, Delete to remove it, or pick a colour to recolour it. A rectangle
  is picked up by its outline, not its inside. Blur strokes stay where they were painted.
  Drag from anywhere else to take the finished picture out of the window and drop it
  into another app (Teams, Outlook, a browser, Finder) as a PNG file.
- **Marker (M):** draw freely. Pick the colour (opacity is in the colour panel) and the width.
- **Arrow (A):** drag from the tail to the point.
- **Rectangle (R):** drag to box something in.
- **Step (N):** click to drop the next number, 1, 2, 3, in the current colour. Press on a number
  that is already there to select and drag it instead of dropping a new one. While Step is on,
  the Next box in the toolbar (in place of Width) shows the number the next click drops: set it
  to 1 to start a new run, which then goes on 2, 3. Numbers count on from the last one dropped,
  and Undo gives back an undone number. A different colour for each run helps readers tell the
  two 1s apart.
- **Blur (B):** paint over an area to blur it out. The Width slider sets how thick the stroke is;
  Marker and Blur each remember their own width. To hide something beyond any doubt, paint over
  it with the Marker in a solid colour instead.
- **Text (T):** click to add a text box and type; Esc finishes. Drag its border to move it, drag
  the corner handle to resize it; text wraps to the width and the box grows as you type. The
  font and size menus and the colour apply to the selected box and to new ones.
- **Crop (C):** drag over the part to keep. Undo brings the rest back.
- **Copy Text (O):** drag over words in the picture to copy them as text. Edit > Copy All Text
  (Cmd+Option+C) reads the whole picture. The words are read on this Mac, from the picture as it
  looks now, so anything blurred or covered stays out.
- **Undo:** Cmd+Z, Cmd+Shift+Z to redo. While typing in a box it undoes the typing.

### Finish

- **Copy & Delete:** Return (or Cmd+Shift+C) copies the finished picture, then closes the
  screenshot without saving it, ready to paste elsewhere.
- **Copy:** Cmd+C copies and keeps the window open. **Save:** Cmd+S saves a PNG (Desktop by default).
- **Discard:** Esc closes the screenshot without copying or saving. It asks first when there
  are markups to lose.

### Window and zoom

- **Resize:** drag any edge of the editor window. A window too narrow for the whole toolbar
  hides controls (font and size first) and shows them again as it widens; the tools and
  Copy & Delete always stay. A window too small for the picture scales the picture down to fit.
- **Zoom:** Cmd+= and Cmd+- zoom in and out (10% to 800%), or pinch on a trackpad. Cmd+0 is
  actual size; Cmd+9 goes back to fitting the window. The title bar shows the zoom when it is
  not 100%.

Exports keep the captured pixels unchanged, at the screen's full resolution, whatever the zoom.

## If something goes wrong

Snapmark writes each step of a capture to `Library/Logs/Snapmark.log` inside its sandbox
container (`~/Library/Containers/local.snapmark/Data/` for a local build, the store bundle ID
in place of `local.snapmark` for the store one). It records steps, sizes
and errors only, never what is on the screen or the text read from it. If the app
quits by itself, macOS keeps a crash report in `~/Library/Logs/DiagnosticReports`, in a file
whose name starts with `Snapmark`.

Dragging the picture out writes a PNG to a temporary folder (`Snapmark-drag` in the user's
temporary directory) for the other app to pick up. Snapmark empties it on launch and on quit.

## Icon

`Resources/AppIcon.icns` is drawn by `swift Scripts/make-icon.swift`. Edit the script and run it
again to change the icon, then rebuild.
