# Buckets

A pixel-style link organizer for iPhone, with browser companions for Chrome, Firefox and Safari.

- **iPhone app:** `iOS/` — SwiftUI app, Share Sheet, widgets, and tests. See [iOS setup](iOS/README.md).
- **Browser extensions:** `extensions/` — local libraries, nested buckets, search, handle-pivot swing physics, backup transfer and recoverable Trash. See [extension setup](extensions/README.md).
- **Web demo:** root Vite project. Run `npm ci`, then `npm run dev`.
- **Sync foundations:** `sync/` — local change journals and database tests. Supabase connection is deferred; automatic cross-device sync is not enabled.

## Browser development

```sh
npm ci
npm run extensions:build
npm run extensions:test
npm run extensions:preview
```

Build artifacts, signing material, local release metadata, dependencies and the separate FileTub workspace are excluded from version control. App Store release artifacts remain on the development machine.
