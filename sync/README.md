# Buckets sync preparation

**Deferred at the user's request on December 22, 2026.** No Supabase project was created or modified, no account was created, and no personal library was uploaded. This is a locally tested foundation, not active cross-device sync.

Implemented:

- iPhone and extension persist an offline outbox containing bucket/link IDs, positions, payloads, operations and deletion markers. Preview images/descriptions are excluded.
- Repeated edits coalesce. A deletion keeps the prior payload so an offline device can be told about it.
- Browser response handling retains conflicts and does not clear edits made during an upload; account binding rejects silent account switching.
- `schema.sql` defines per-user rows, RLS, revision-based writes, idempotent retry handling, explicit restore after deletion, and paginated reads including tombstones.
- An isolated PostgreSQL/PGlite test exercises the SQL, row isolation, retry handling, stale edits, and explicit restores. It does not contact Supabase.

Not connected yet:

1. Choose a dedicated Supabase project and confirm any project cost.
2. Generate the deployment migration using the Supabase CLI, apply the reviewed schema, run Supabase advisors, and test actual API grants/RLS using two test accounts.
3. Add email-code sign-in, production email delivery, platform session storage, and explicit consent to upload the current local library. Store iPhone sessions in Keychain and extension sessions in trusted extension storage; never ship service-role credentials.
4. Connect the two platform outboxes to the RPC, implement remote materialization/relationship repair, conflict recovery UI, durable acknowledgement handling on iPhone, retry scheduling and account sign-out/switching semantics.
5. Test Chrome ↔ iPhone saves, offline edits, moves/reordering, deletes, restores, duplicate migration, simultaneous edits, network loss, and token expiry against the live project.
6. Update privacy policy and Apple/Firefox/Chrome disclosures before enabling uploads in a released build.

Until then, local use and backup import/export remain the working transfer path. The shipped extension requests no network permissions; no server credentials are configured. The iPhone app has no sign-in or network sync UI.

Run isolated checks:

```
npm ci --prefix sync --ignore-scripts
npm test --prefix sync
node --test extensions/tests/*.test.mjs
```

The schema is a reviewed deployment source, not an applied migration. Create a timestamped migration with `supabase migration new` when project work resumes. No migration history or production database has been touched.
