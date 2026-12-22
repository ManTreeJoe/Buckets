# Buckets iPhone demo

Open Buckets.xcodeproj in Xcode, choose an iPhone simulator, and run the Buckets scheme. Native SwiftUI, iOS 17+, with local storage and sample links on first launch.

## Try it

- Save a link with the raised green + button; assign a bucket or leave it in The Spill.
- Search titles, URLs, notes and tags; mark favorites; tap a link to open it, or the ellipsis to edit it.
- Scroll the bucket rail to swing the pixel buckets. Fuller buckets move more slowly. Reduce Motion disables swinging.
- Settings → Appearance changes the actual home-screen icon color and system/light/dark mode.
- Each link's share icon opens the iPhone Share Sheet.
- In Safari or another app, share a web link → Buckets. Name it and choose a bucket or The Spill. Open Buckets to see the saved link.
- Add the Buckets widgets from the home-screen widget gallery: **Drop a link** (small) opens the save form; **Your buckets** (medium) opens the first three buckets, The Spill, or the save form. Counts update after saves, subject to iOS widget refresh scheduling.

The navigation bar stays visible above the keyboard while searching. Save depresses onto its raised base with haptic feedback; selected tabs appear recessed.

## Build and signing

For a simulator build with working shared storage:

```
xcodebuild -project iOS/Buckets.xcodeproj -scheme Buckets -sdk iphonesimulator -configuration Debug -derivedDataPath iOS/build CODE_SIGN_IDENTITY=- CODE_SIGNING_ALLOWED=YES build
```

The app, share extension and widget extension all use `group.com.buckets.demo`. Signing is needed for the simulator to grant access to that shared container. On a physical iPhone, choose your development team for all three targets and register the matching App Group in Signing & Capabilities. Bundle IDs may need to be changed for your account; update the App Group in all entitlements and SharedStore.swift together.

The main library stays in Documents/buckets-library.json. Extensions read an atomic snapshot in the App Group. Shared links are queued as separate files, then imported on app activation; the app clears each queued file only after the main library is saved. No accounts, backend, tracking or cloud sync.

## Video

YouTube and Vimeo use embedded players, direct MP4/MOV/M4V/HLS links use native AVPlayer, and Instagram/TikTok permalinks use portrait embeds. Stories and short social links use in-app Safari. Playback depends on provider access and an internet connection, with an original-page fallback.

Full signed build installed on Tree-Phone with the widget and Share Sheet extensions. All three targets have the development team selected and share the registered `group.com.buckets.demo` App Group.

## Bucket organization

The green + offers Save a link and Add a bucket. Create or edit a bucket to choose its parent in Location. Long-press a bucket to edit/delete it; links can be deleted through their editor or a long-press menu. Bucket deletion preserves links in The Spill and promotes child buckets to the deleted bucket's parent. Search returns both matching buckets and links. The bucket grid reacts to vertical scroll with per-bucket spring parameters; link counts (including nested contents) increase inertia and reduce swing. Existing flat libraries remain compatible.

Bucket appearance includes 11 colors and Plain/Flowers/Stripes/Checker/Stars patterns with editor previews. The + popup uses the retro sheet controls. Links use category icons and open in a WKWebView browser with matching chrome; playable video links use the in-app player with a matching header and original-page fallback. Website content and provider/native video controls retain their own rendering.

Hold and drag buckets or links to reorder them. Bucket reordering stays within its parent; link reordering preserves bucket membership. Counts include all nested links, including in widgets.

Drag a bucket onto the center of another bucket to nest it; drop near its edge to reorder siblings. The center highlights DROP INSIDE. Drag a link onto a bucket to move it there. Nesting rejects self and descendant targets.

Organization tools: Undo restores the last drag placement/order without replacing link content. Tap breadcrumbs to jump to any ancestor. Duplicate alerts compare normalized URLs in app and Share Sheet and offer Keep both. Quick drop appears during a drag with up to six recent/available destinations. Put a lid on via bucket menu or editor to archive a whole branch; Lidded buckets lets you browse and restore it.

Bucket motion now integrates angle and angular velocity with damping, retaining momentum after scrolling stops and sleeping when settled. Reduce Motion disables it. The horizontal rail displays two aligned bucket slots, snaps when released, and lets swinging art draw outside the inset scroll bounds. Appearance sheet applies the selected color scheme live.

Drag behavior revised: native UIKit sources provide text-typed local drag items and close Quick Drop on session end/cancel. Hover normal sibling tiles to reorder immediately; Quick Drop destinations nest buckets. Normal tiles accept links into buckets.

Automatic previews use LinkPresentation plus webpage description metadata, cache a compressed thumbnail locally, preserve manual names/notes, and support Refresh preview. Header menu > Select links enables bulk Move, Favorite/Remove favorites, and confirmed Delete; bulk moves can be undone. Release drafts and archive are under iOS/release; store submission still requires support/privacy URLs, contact details, App Store Connect record, and device testing.

Build 4 release polish: Settings contains JSON library export/import (50 MB cap, merge preserves current edits), automatic preview toggle and manual refresh feedback. New-install hint disappears after first saved item. Accessibility sizes use one-column buckets and scaled text; action icons keep 44pt targets. Quick Drop overlays the bar without shifting drag sources. Link long-press menu was removed to prevent conflicts with native dragging; editing/refresh remain in the details sheet. Native UI tests in BucketsUITests verify real drag gestures and cleanup using isolated sample simulators.

Build 5 (installed development build): Settings > Bucket Toss is a local offline mini-game. Flick upward to catch a moving hook, with cycling bucket weights, three lives, and a persistent local best score. Assisted toss supports play without flick gestures, and Reduce Motion softens the hook movement. Model checks cover catches at all weight levels, repeated-shot rejection, missed-round endings, and reduced-motion assisted play. Simulator interaction verified manual flick, assisted scoring, and best-score persistence on reopen. App Store draft still uses uploaded build 4 until a new release archive is prepared.

Browser companion extensions now live in `../extensions/` (Chrome, Firefox, and a separate Safari macOS/iOS wrapper). They use independent local libraries with the same version-1 backup format. No automatic sync or changes to the existing iPhone app target were introduced. See `../extensions/README.md` for development installation and transfer steps.

## December 22, 2026 release update

Build 7 (1.0.0) is uploaded, processed and attached to the App Store draft; it has not been submitted for review. The main app, widgets and Share Sheet all report build 7. See release/SubmissionStatus.json for remaining publication requirements. Older build 4/5 notes above describe historical checkpoints.

Visible bucket options support deletion into persistent Settings > Trash. Share Sheet can create nested buckets, select them immediately and save an optional note with the link in one atomic capture. Native UI tests verified both create/delete/restore and Safari sharing through to import into the app. The share extension includes its own required-reason privacy manifest.

The device-local change journal and tested SQL foundation do not enable cloud sync. Supabase setup remains deferred. Public app/support/privacy pages are prepared in /Users/tree-3/Documents/personal-site-app-pages on codex/app-pages; not deployed.

## Home, saving and drag refinements

Home shows the root-bucket rail and the five newest unarchived links, sorted by save date. **View all** opens the bucket grid; **All links** opens the complete library in saved order. Recent links keep chronological order, so manual link reordering is available in All links and bucket lists. A Recent link can still be dragged into a bucket.

The content uses 12pt side margins and a compact brand header while respecting system safe areas and the fixed bottom bar. Saving remembers the last valid destination shared with the Share Sheet, prioritizes the current open bucket, offers recent destination shortcuts and pins Save above the keyboard. Cancelling a duplicate warning leaves the editor draft intact.

Bucket tiles use long press for dragging, with visible options menus for edit/delete. Sibling targets show REORDER; the Quick drop tray temporarily occupies the bottom bar’s existing space for nesting or moving links, keeping list drop targets uncovered. Its targets show DROP INSIDE. Holding a drag near a scroll edge scrolls the enclosing list/rail, and its timer stops when the drag ends or the source disappears. These source refinements are newer than the currently uploaded App Store build 7.

For repeatable organization UI checks, install the app on a disposable simulator named **Buckets Refinement Checks**, then run `python3 iOS/UITests/seed-simulator.py <SIMULATOR_UDID>`. The script refuses other simulator names and seeds two buckets/seven synthetic links. Use that fixture for reorder/Undo, nesting, drag cancellation, link drops, Home/save destinations, and edge-scroll tests. The fresh-launch-hint test instead needs an empty installation. Reseed before a complete run so a failed drag cannot contaminate later expectations.

Validated December 22, 2026: seven native UI checks passed together from a clean fixture (bucket reorder/Undo, Quick drop nesting/Undo, cancellation cleanup, Home/save/duplicate draft/The Spill destination, link-to-bucket move/Undo, link reorder/Undo, and bottom-edge drag scrolling). Swift model checks and all 15 browser-extension tests passed. The full-screen Home layout was visually checked in the iPhone 17 Pro simulator. Physical-phone testing of these newest refinements remains separate.
