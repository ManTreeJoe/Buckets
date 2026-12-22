# Buckets browser extensions

Development version 0.1.0 for Chrome, Firefox, and Safari. This is a browser companion with its own local library, not an automatic connection to the iPhone library. No cloud service, account, analytics, page injection, or background browsing collection.

## Try it

### Chrome

1. Open `chrome://extensions`.
2. Enable Developer mode.
3. Choose **Load unpacked**, then select `extensions/dist/chrome`.
4. Pin Buckets and click its button on a web page. Edit the title, choose a bucket or The Spill, add a note, and save.
5. Click **Library** to search links and buckets, create nested buckets, favorite or delete links, and import/export.

### Firefox

1. Open `about:debugging#/runtime/this-firefox`.
2. Choose **Load Temporary Add-on**, then select `extensions/dist/firefox/manifest.json`.
3. Use the Buckets toolbar button on a web page.

Temporary add-ons unload when Firefox closes. Regular installation requires Mozilla signing. The build targets Firefox desktop 140+ (Android 142+ is declared for permission-schema compatibility; mobile UI has not been tested).

### Safari

Open `extensions/safari/Buckets Browser/Buckets Browser.xcodeproj` in Xcode. Choose the **Buckets Browser (macOS)** scheme for your Mac, or **Buckets Browser (iOS)** for a simulator or iPhone. Set your signing team for device installation, build and run, then enable Buckets Browser in Safari's Extensions settings. macOS and iPhone simulator builds have passed; this has not yet been enabled or tested in a real Safari session.

The generated Safari project is a **separate development companion**. It is not embedded in the existing Buckets iPhone target, and does not share its App Group storage. The Mac app in `build-safari/Build/Products/Debug` is an unsigned development artifact, not a notarized distribution download. Public Safari distribution requires signing and an App Store submission. No browser-store submission was made.

## Move links to/from your iPhone

1. In the browser Library, expand **Transfer & backups**, then **Export backup**.
2. Transfer `Buckets-backup.json` to your phone using AirDrop or Files.
3. In the Buckets iPhone app, open Settings → Import backup.
4. To bring your existing iPhone buckets into the extension, export a backup from the app and import it in the browser Library.

Imports merge by UUID and preserve existing edits. They do not propagate edits or deletions of items already present on the other device. Export/import is a transfer mechanism, not two-way sync. Each browser/profile has separate storage. Export before uninstalling. Files may contain your private URLs, notes, and cached previews from the iPhone app.

## Build and check

From the repository root:

```
node extensions/scripts/build.mjs
node --test extensions/tests/*.test.mjs
npx web-ext lint --source-dir extensions/dist/firefox
```

The build refreshes all three `dist` folders and copies Safari resources into the generated Xcode project. No build-time dependencies are needed. Production files are CSP-safe local modules, with no remotely loaded scripts or network requests. Only `activeTab` and `storage` permissions are requested. `activeTab` reads the URL/title after the user invokes the toolbar popup; only pages explicitly saved are retained. The extension's own pages use Web Locks to serialize library writes across windows. iPhone backups are capped at 50 MB; browser storage quotas can reject large imports, in which case the previous library remains intact and an error is shown.

For native format interoperability:

```
swiftc iOS/Shared/SharedStore.swift extensions/tests/swift-bridge.swift -o /tmp/buckets-extension-bridge
/tmp/buckets-extension-bridge /tmp/buckets-extension-backup.json /tmp/buckets-swift-backup.json
```

The bridge expects a test fixture with two nested buckets and one newly created link. Its round trip through the actual iPhone `BackupCodec` was verified, including Foundation reference-date timestamps.

## UI verification

`node extensions/scripts/preview.mjs` starts a local UI preview on port 4178. The preview injects a test-only browser API adapter and stores disposable sample data in the preview origin; it is **not included in packaged extensions**. Popup save, duplicate prevention, bucket creation, and persistence were checked through this preview. This does not verify the actual browser extension APIs in Chrome, Firefox, or Safari; installation smoke tests on each browser remain before release.

## Privacy

Library and appearance settings stay in the browser profile. No developer server receives saved links. Export downloads a file only when requested; following a saved link opens its website and that site's privacy practices apply. The Firefox manifest declares no data collection. No native-messaging permission, host access, cookies, history access, or content scripts are requested.

Implementation references: [Chrome extension manifests](https://developer.chrome.com/docs/extensions/reference/manifest), [Firefox browser settings and data permissions](https://developer.mozilla.org/en-US/docs/Mozilla/Add-ons/WebExtensions/manifest.json/browser_specific_settings), [Apple Safari extension packaging](https://developer.apple.com/documentation/safariservices/packaging-a-web-extension-for-safari).

## Bucket motion

Bucket artwork pivots at the handle. Pointer movement, keyboard focus, horizontal rail scrolling, and vertical page scrolling add momentum, followed by a damped settling swing. Stable bucket identities vary the rhythm and direction; recursive link counts use the iPhone mass curve, keeping 10 links light and gradually slowing larger collections. Motion stops when settled or when the page is hidden, and respects the system Reduce Motion setting. The preview browser currently reports Reduce Motion, so its artwork stays still under that preference. Physics tests cover continued oscillation, settling, identity variation, and nested link counts.

## December 2026 cleanup

Bucket tiles now expose **•••** options for rename, location, color, and deletion. An open bucket also shows Edit and Delete actions. Deleting a bucket moves its direct links to The Spill and promotes nested buckets instead of deleting them. A persistent Trash restores deleted buckets and links, including after reopening the browser. Later edits and moves are preserved when restoring.

Device-local sync journals now record offline changes and deletion markers. Supabase project setup was deferred by the user: there is **no active sync, sign-in, upload loop, or cloud account**. See `../sync/README.md` for the tested database/outbox foundations and the remaining connection work.
