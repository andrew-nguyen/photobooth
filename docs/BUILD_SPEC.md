# Photobooth — build spec

Native SwiftUI iPad photobooth kiosk. Reused across many events. An admin sets up a
session, locks the iPad with Guided Access, and guests run it themselves.

## Platform and project

- Xcode 27.2, Swift 6.4 toolchain, **Swift language mode 5** (`SWIFT_VERSION = 5.0`).
- iPadOS 17.0 minimum, iPad only (`TARGETED_DEVICE_FAMILY = 2`).
- **Portrait only** (portrait + upside-down), requires full screen, status bar hidden, idle timer disabled while a session runs.
- `Photobooth.xcodeproj` at repo root, hand-written, using **file-system synchronized groups**
  (`PBXFileSystemSynchronizedRootGroup`, objectVersion 77) so new files under `Photobooth/` and
  `PhotoboothTests/` are picked up with no project edits. No third-party dependencies. No XcodeGen.
- Targets: `Photobooth` (app, bundle id `com.photobooth.app`), `PhotoboothTests` (unit tests, hosted by the app).
- Generated Info.plist via build settings (`INFOPLIST_KEY_*`): `NSCameraUsageDescription`,
  `NSPhotoLibraryUsageDescription`, `NSPhotoLibraryAddUsageDescription`.
- Resources in a synchronized group are copied **flat** into the bundle; keep resource file names unique.
- Simulator for verification: `iPad Pro 11-inch (M5)`, UDID `FEAB413B-D89B-4CA3-923F-9E32CF7C07A3`.
  Build with `xcodebuild -project Photobooth.xcodeproj -scheme Photobooth -destination 'id=FEAB413B-D89B-4CA3-923F-9E32CF7C07A3' -derivedDataPath build build` (and `test`).

## Code rules

- Small focused files (under ~300 lines), organised by feature. Functions under ~50 lines.
- Value types and immutable updates for models; no hidden shared mutable state.
- Every error is handled and surfaced: a plain-language message for the person at the iPad, `os.Logger` for detail. Never swallow errors.
- No hardcoded magic values; put tunables in one `Constants`/config namespace.
- Services sit behind protocols so the guest flow and stores can be unit tested with fakes.
- Unit tests (XCTest or Swift Testing) for all pure logic: models, stores, strip layout, contact validation, PIN, guest flow state machine. Write tests first where practical.
- Guest contact details (phone/email) are used only to pre-fill the compose sheet. **Never persisted, never logged.**
- PIN is stored in the Keychain as a salted SHA-256 hash, never in plain text.

## Layout

```
Photobooth/
  App/         PhotoboothApp, root router (first-run PIN → setup → guest flow), Constants
  Models/      SessionConfig, CaptionFont, Backdrop, BackdropCategory, CapturedSet, StripChoices, ContactMethod
  Services/    SessionStore, PINStore, BackdropLibrary, FrameSource (+Camera, +Simulated),
               CapturePipeline, Compositor, StripComposer (+StripLayout, CaptionTitleFitter, CaptionTone,
               CaptionRenderer), PhotoLibrarySaver,
               ContactValidator, ComposeService (Mail/Messages wrappers)
  Features/
    Guest/     GuestFlowModel (state machine) + Attract, Capture, Review, Strip carousel, Send, Done views
    Admin/     AdminGate (corner hold + PIN pad), SetupView, BackdropPicker, RecentSessions, PIN setup/change
  Resources/   backdrops.json, backdrop-*.jpg, sample person assets
PhotoboothTests/
Tools/         GenerateBackdrops.swift (macOS script that renders the backdrop art)
```

## Models

- `SessionConfig` (Codable, Equatable, Identifiable): `id`, `eventName`, `eventDate`, `albumName`,
  `photoCount` (default 3, range 1–6), `countdownSeconds` (default 5, range 1–10), `backdropIDs`, `captionFont`, `createdAt`.
  - `eventName` may contain line breaks: each non-blank line is one title line on the strip (`titleLines`).
    Everywhere else (album name, start screen, message subject) it is used on one line (`eventNameSingleLine`).
  - `backdropIDs` is the ordered set of strip backgrounds guests choose from; the first is the default
    (`backdropID`). Sessions saved with a single `backdropID` load as a set of one.
  - `captionFont` (`CaptionFont`): one of fourteen fonts that ship with iPadOS (San Francisco, SF Rounded, Avenir Next, Futura,
    New York, Didot, Copperplate, American Typewriter, Marker Felt, Noteworthy, Snell Roundhand, Savoye, Chalkduster, Party). Missing or unknown values load as San Francisco.
  - Has a `validated()`/validation errors API (non-empty event and album names, at least one background, ranges clamped,
    blank title lines and repeated backgrounds dropped).
- `Backdrop`: `id`, `name`, `category` (`holidays`, `birthday`, `anniversary`, `custom`), image location (bundled file name or imported file URL).
- `ContactMethod`: `.text(phone)`, `.email(address)`.
- `CapturedSet`: the individual photos (plain camera image, 3:4, mirrored) plus the strip image and its JPEG.
- `StripChoices`: a finished set of photos plus a half-size preview strip per session background, waiting for the guest to pick.

## Services

- **SessionStore** — current session + up to 10 recent sessions, JSON in Application Support. Loading a recent session yields a copy with a new id and today's date.
- **PINStore** — set / verify / change 4-digit PIN (Keychain). Tri-state-plus `PINState`
  (`absent` / `present` / `unavailable` / `unreadable`) drives routing: only `absent` offers Create PIN; a Keychain
  read error fails closed ("Secure storage isn't available right now" + Retry); an unreadable record offers
  "Reset Photobooth" (typed confirmation; erases the PIN, current session and recents). A running event keeps
  serving guests in both error states. Gate failed attempts and lockout deadline persist in `UserDefaults`.
- **BackdropLibrary** — the **strip backgrounds**: bundled art from `backdrops.json` + custom ones imported from Photos
  (copied into Application Support as JPEG, max 2048 px long side; imports over 50 MB are refused before decoding).
  Import, delete custom, load `UIImage` by id. Backdrops are never used on the camera image.
- **FrameSource** protocol — delivers frames (`CIImage`, upright, un-mirrored). `start()`, `stop()`, async permission state.
  - `CameraFrameSource`: `AVCaptureSession`, front wide camera, `AVCaptureVideoDataOutput` at 1920×1080 or better,
    delivering upright portrait frames (handles portrait and upside-down). Restarts itself after a runtime error,
    when an interruption ends, and when the app returns to the foreground.
  - `SimulatedFrameSource` (used when `targetEnvironment(simulator)` or no camera): a drawn sample person in a room
    with a gentle sway, ~15 fps.
- **CapturePipeline** — shared by Setup and the guest flow through `CameraLease`s; the camera stops and the last
  frame is forgotten when the last lease is released. A still is refused (`noFrameAvailable`) if the newest frame
  is older than 0.5 s. The guest screen's `CameraHealthMonitor` disables Start and says so plainly while the camera
  isn't sending frames, retrying automatically.
- **Compositor** — **what the camera sees, nothing replaced**: crops the frame to **3:4 (portrait)** and mirrors it
  horizontally (selfie view); captured photos are **mirrored the same as the preview**, so the photo matches what
  guests saw. One shared Metal-backed `CIContext`. Preview renders into an `MTKView`, not per-frame `UIImage`s.
- **StripComposer** — pure function: `[UIImage]` + event name + date + font + background (+ scale) → strip `UIImage`.
  The chosen backdrop is aspect-filled across the **whole strip canvas** (the built-in gradient if it can't be
  loaded), then N portrait **3:4** photos stacked down the middle, each with an 8 px white keyline and a soft shadow,
  then the **caption drawn straight onto the artwork** (no panel): the title (bold face, up to 3 lines) and the
  long-format date (regular face) in the session's font.
  - **Background fit** (`StripArtwork`, `BackdropFit`): `fill` (default) enlarges the art until it covers the strip,
    cropping the sides. `frame`, for border artwork with an open centre, scales the art to the strip's width so both
    side borders show, keeps the top and bottom of the art whole, and repeats the band between them an odd number of
    times with every other copy mirrored (`FramedArtworkLayout`), so nothing is stretched and no join shows. Set per
    backdrop with `"fit": "frame"` in `backdrops.json`; imported backgrounds always fill.
  - **Caption colour** is automatic: the artwork behind the caption is averaged (`BackgroundLuminance`) and the text is
    white or near-black, whichever has the higher contrast (`CaptionTone`). Every line gets an outline and a soft
    shadow in the opposite tone (`Constants.Caption`).
  - **Title lines** (`CaptionTitleFitter`): the admin's line breaks are kept; all lines share one size, shrunk from
    84 down to 44 until the widest fits; a line still too wide wraps at a word; anything past 3 lines is folded into
    the last line and cut with an ellipsis.
  - Layout (`StripLayout`, `Constants.Strip`): photo 840×1120, side margins 170, top margin 320, gaps 90,
    footer gap 90, caption area 840×300 **plus 100 per title line after the first**, bottom margin 150 → canvas
    1180 px wide (3 photos, one title line: 1180×4400; 6 photos: 1180×8030; each extra title line adds 100).
  - `scale` below 1 renders the same layout smaller (guest carousel previews at 0.5, the Setup preview).
  Composed and JPEG-encoded off the main actor.
- **PhotoLibrarySaver** — requests `.readWrite` Photos access, finds or creates the album by exact name
  (saves are serialised and the album id cached, so concurrent saves never create duplicate albums),
  adds each photo and the strip (together, or the photos first and the strip later). Clear errors when access is denied.
- **ContactValidator** — email syntax check; phone: strip formatting, accept 7–15 digits with optional leading `+`.
- **ComposeService** — SwiftUI wrappers for `MFMailComposeViewController` and `MFMessageComposeViewController`
  with recipient, subject/body ("Your photos from <event>") and the strip attached as JPEG.
  When `canSendMail()` / `canSendText()` / `canSendAttachments()` is false (always the case in the simulator),
  show a plain alert saying so and let the guest pick the other method or skip.

## Guest flow (state machine: `GuestFlowModel`, `@Observable`, injected clock + services)

`attract → countdown(shot i of N) → flash/freeze → … → composing → review → send → done → attract`

With more than one session background: `… → composing → choosing (strip carousel) → composing → send → done → attract`

- **Attract**: live camera preview (plain, mirrored) full screen, event name (in the session's caption font), one very large Start button.
- **Countdown**: big number in the top third, directly under the "Photo i of N" pill, so the centre and lower two-thirds (faces) stay clear. At zero: white flash, shutter haptic/sound, 1 s freeze of the captured shot.
- **Cancel** (countdown screens): a Cancel button at the bottom edge stops the shoot and returns to the start screen.
  Photos already taken that turn are discarded and nothing is saved. It is not offered once the last photo is taken.
- **Review** (session with one background): the finished strip, buttons **Send** and **Retake** (one retake of the whole set per turn; button hides after use).
- **Strip carousel** (session with two or more backgrounds; replaces Review): the guest's strip on every session
  background, side by side in the admin's order, scrolling left and right with about three visible at once.
  **Tapping a strip shows it large with "Use this strip" and "Back"**: confirming composes and saves it and goes to
  Send; Back returns to the carousel. **Retake** sits under the carousel (once per turn).
  Guests never choose a background before the photos.
- **Send**: segmented choice **Text / Email**, one field; Text uses a large in-app number pad (0–9, +, delete; keys ≥ 88 pt), Email the system email keyboard; **Send** (disabled until valid) and **Skip**. Send opens the compose sheet.
- **Done**: "Thanks!" and auto-return to Attract after 5 s.
- **Saving with a carousel**: the photos are saved as soon as they are all taken; the full-size strip is composed and
  saved when the guest confirms one. If they retake, walk away (idle reset) or the session changes instead, the strip is
  saved on the default (first) background, so every set of photos always has a strip in the album.
- **Saving**: every individual photo and the strip are saved to the session album as soon as the strip is composed, sent or not; retaken sets are saved too, and a set whose photos were all taken is saved even if the turn is reset meanwhile. A save failure shows a non-blocking banner (kept until dismissed; a slower earlier save can't overwrite it) and is logged; the guest flow continues.
- **Idle reset**: 60 s with no touch on any non-attract screen returns to Attract (not while a compose sheet is open or a countdown is running).
- Large touch targets (min 88 pt for primary actions), high contrast, Dynamic Type friendly, VoiceOver labels.

## Admin

- **Gate**: invisible 88×88 pt hot zone in the **top-left** corner on every guest screen; hold 3 s → PIN pad (4 digits). Wrong PIN shakes and clears; 5 wrong tries → 30 s lockout. Cancel returns to the guest screen.
- **First launch**: set PIN (enter twice) → straight to Setup (no PIN pad). Later launches with no current session ask for the PIN.
- **Idle re-lock**: an open PIN pad with no input for 60 s closes back to guests; Setup opened during a running session with no interaction for 5 min returns to guests without saving.
- **Setup — one screen, portrait, stacked** (not a wizard): previews in a band across the top, form below, Start Session pinned at the bottom:
  - Form: Event name (**multi-line, up to 3 lines; Return starts a new title line**), Date (defaults to today),
    Album name (**mirrors the event name on one line until edited by hand**), Photos stepper (1–6),
    Countdown stepper (1–10 s), **Strip lettering** (one font for the session, chips lettered in their own face),
    **Strip backgrounds** grid with category filter chips `All / Holidays / Birthday / Anniversary / Mine` and an
    **Import** tile (`PhotosPicker`, no permission prompt); long-press a custom background to delete it.
  - The grid is **multi-select**: tapping a tile adds it to or removes it from the set guests pick from. Chosen
    tiles show their number in tap order; number 1 is the default. The last one can't be removed.
  - Top band: the plain live camera preview (exactly what guests see), and a **strip preview** in the real layout on the default background with the title, date and font. Tapping the strip preview opens it full screen (tap or Done to close).
  - **Recent sessions** menu: load a past setup to tweak.
  - **Start Session**: validates, checks camera + Photos permissions and explains plainly what is missing (with an Open Settings button), saves the session, then shows a one-time reminder: "Triple-click the top button to start Guided Access."
  - **Change PIN** and **End Session** in a small settings menu.
- Re-entering admin during an event opens the same Setup screen pre-filled with the current session.

## Backdrops (bundled strip background art)

Used only as the background of the strip, never on the camera image.

Rendered by `Tools/GenerateBackdrops.swift` (run on macOS with `swift Tools/GenerateBackdrops.swift`), written to
`Photobooth/Resources/` as `backdrop-<id>.jpg`, **1536×2048 (3:4 portrait)**, JPEG quality ~0.85, plus `backdrops.json`:

```json
[{ "id": "christmas-snow", "name": "Snowy Christmas", "category": "holidays", "file": "backdrop-christmas-snow.jpg" }]
```

An entry may add `"fit": "frame"` (see Background fit above); the 14 `rustic-*` backdrops (941×1672) do.

Categories: `holidays`, `birthday`, `anniversary`. The art is aspect-filled behind the whole strip; it shows in the
taller top margin, the side margins and the gaps between photos (the existing images were drawn for an earlier
camera-backdrop design, which is why their detail sits at the top and edges; they are used unchanged).
