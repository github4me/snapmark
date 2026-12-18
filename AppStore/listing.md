# Inkshot: Mac App Store listing

Last updated: 18 December 2026

Everything to enter in App Store Connect for the first release. "Inkshot" is the working
name: replace it throughout if the store name changes.

## App record (New App)

| Field | Value |
|---|---|
| Platform | macOS |
| Name | Inkshot: Screenshot Markup (plain "Inkshot" is held by another developer's record) |
| Primary language | English (Australia) |
| Bundle ID | The one registered for the app (it is in `Signing.local.xcconfig`) |
| SKU | inkshot-mac-1 |
| User access | Full access |

## App information

| Field | Value |
|---|---|
| Subtitle | Capture, annotate and share |
| Primary category | Productivity |
| Secondary category | Utilities |
| Content rights | Does not contain, show or access third-party content |
| Age rating | Answer "None" or "No" to every question. Result: 4+ |

## Pricing and availability

| Field | Value |
|---|---|
| Price | Free |
| Availability | All countries and regions |

## App privacy

| Field | Value |
|---|---|
| Privacy policy URL | https://github.com/github4me/snapmark/blob/main/PRIVACY.md |
| Data collection | "No, we do not collect data from this app" |

The app has no network code and no network entitlement, so it cannot send anything anywhere.

## Version 1.0

### Promotional text (170 characters at most)

Capture, mark up and paste in seconds. Arrows, numbered steps, blur and text, in a small menu bar app that keeps everything on your Mac.

### Description

Inkshot is a small menu bar tool for the screenshots you take to explain something. Capture an area, a window or the whole screen, mark it up, and paste it wherever you were heading.

CAPTURE
• Press Cmd+Shift+2, or use the camera icon in the menu bar
• Drag an area, press Space to pick a window, or Return for the full screen
• Change the shortcut to any combination you like

MARK UP
• Marker, arrows and rectangles in any colour and width
• Numbered steps: click to drop 1, 2, 3
• Blur: paint over details you would rather not show
• Text in any installed font, with resizing and wrapping
• Crop to the part that matters
• Copy Text: drag over words in the picture to copy them as text

FINISH
• Return copies the picture and closes it, ready to paste
• Save a PNG, or drag the picture straight into another app
• Exports keep the captured pixels at the screen's full resolution

PRIVATE BY DESIGN
• No account, no ads, no analytics
• Inkshot has no internet access, so your screenshots stay on your Mac until you share them
• Text is read on your Mac

Inkshot is free. It needs Screen Recording permission, which macOS asks for the first time you capture.

### Keywords (100 characters at most, comma separated)

screenshot,annotate,markup,blur,arrow,capture,snip,redact,crop,steps,text,ocr,screen,menu bar

### URLs

| Field | Value |
|---|---|
| Support URL | https://github.com/github4me/snapmark/issues |
| Marketing URL (optional) | https://github.com/github4me/snapmark |

### Copyright

2026 Reticle Information Technology Pty Ltd

### Screenshots (Mac, 2880 x 1800)

1. `AppStore/screenshots/1-mark-up.png`
2. `AppStore/screenshots/2-blur.png`
3. `AppStore/screenshots/3-steps.png`

### Build

Upload `build/appstore/Inkshot.pkg` with Transporter, or from Xcode's Organizer
(Distribute App > App Store Connect), then pick the build on the version page.

Export compliance: the app uses no encryption (`ITSAppUsesNonExemptEncryption` is already
set to false, so App Store Connect should not ask).

## App Review information

| Field | Value |
|---|---|
| Sign-in required | No |
| Contact | Your name, phone number and email (not shown publicly) |

### Notes for the reviewer

Inkshot is a menu bar app: it has no Dock icon and no main window. Look for the camera icon in the menu bar.

To try it:
1. Click the camera icon and choose Capture Area, or press Cmd+Shift+2.
2. The first capture asks for Screen Recording permission. Turn Inkshot on in System Settings > Privacy & Security > Screen & System Audio Recording, then quit Inkshot from the camera icon and open it again.
3. Capture again and drag over part of the screen. The editor window opens with the picture.
4. Use the toolbar to draw, add arrows, numbered steps, blur or text. Press Return to copy the picture and close the window, or Cmd+S to save it.

Screen Recording is used only to take the screenshot the user asks for. The app has no network access, collects no data and needs no account. Start at Login is off by default and is only turned on from the camera menu.

## Other steps in App Store Connect

- **Agreements:** the Free Apps agreement must be active (Business section).
- **Digital Services Act:** declare trader or non-trader status (Business > Compliance). This is a self-assessment. A free hobby app with no revenue may be a non-trader, but the declaration is yours to make.
- **Seller name:** the account is an individual one, so the store shows the account holder's name as the seller.

## Before submitting

- Try drag-out to another app and Start at Login in the signed build. Both are described above and neither has been confirmed under the sandbox yet.
