# Public Booking — Stability & Growth Preview (2026-12-19)

Base: exact Vercel production commit e4e6ae717d0676d05726704876d1fe171db941e2.

## Scope
- Preserve the existing Arabic RTL design, sponsor placements, three public pitches and request-not-confirmation model.
- Split entry analytics (page_entry) from a successfully displayed availability (page_ready), retaining the venue-scoped legacy page_view once, add load duration/error, validation, WhatsApp, share and alternative-slot diagnostics.
- Ignore obsolete venue-config and slot responses; clear stale state during navigation; retry availability without stale actions.
- Calculate the Cairo operational date with Intl.DateTimeFormat; exclude calendar dates outside the backend's calendar-day horizon; use actual dates in overnight request/summary/share.
- Inline validation, Arabic/Persian digit normalization, selection lock during submission, existing ambiguous-result fingerprint guard.
- On-demand exact-hour alternatives from other publicly enabled venues; revalidate the chosen venue and time before giving a selectable form.
- Prefill WhatsApp inquiry with venue/date/time only; do not send names, phone numbers or messages automatically.
- Explicit opt-in saved last venue and fields, retain 90-day expiry and erase control; fresh consent remains unchecked.
- Add structured data from verified public venue addresses/maps. No new paid service, no auth or payment changes.

## Safe preview
Only verified production hostnames use the live client. All other hosts (and ?demo=1) use an in-memory demo client. Preview data is fictional; all booking requests, interest, analytics, WhatsApp and share actions are simulated. Preview does not persist customer details or install the service worker. The canonical and stable production alias remain unchanged.

## Analytics SQL release gate
The existing extended pitch_public_event RPC silently drops new events. Staged forward and rollback scripts in database/ replace ONLY its allowlist, retaining signature, ownership, grants, rate-limit and write path. They check the live function-definition hash to stop on drift. No database SQL was applied during preview. Do not release the frontend until the forward SQL is reviewed and applied in the intended project. If a later release fails, the old frontend remains compatible with the additive SQL; rollback only if required. No RLS, grants, business-isolation logic, customer or booking data is changed by the event migration.

To preserve existing admin dashboard venue filters and measurement comparability, page_view retains the legacy venue-scoped meaning once availability first renders. New page_entry denotes entry and is venue-neutral; page_ready identifies the selected venue after availability renders. Use the version metadata and release date when comparing pre/post funnel metrics. Browser visits that never execute JavaScript cannot be measured by this client.

## Slot safety SQL release gate
The staged slot-safety migration and rollback preserve existing request and availability signatures, advisory locks, pricing, rate limiting, and venue isolation. They apply the existing active venue closure overlap rule to every available/requested hour, reject already elapsed/current-hour requests and spans crossing the calendar horizon, and reject null date/hour/span. The frontend also blocks stale past-slot selection and submission. The two original live function hashes are guarded; no SQL has been applied. The pending hold expiry and admin workflow remain unchanged.

## Tests
- `node tests/public-booking-logic.cjs`: dependency-free mocked RPC/DOM logic checks (19).
- `node tests/public-booking-preview.cjs`: Playwright regression suite, all network intercepted; requires a working local Chromium binary. Not executed successfully in this environment because the browser binary is missing. Run at 320/375/390/430 widths before production, plus physical iOS Safari/Android QA.
- Live DB function definition hash matched the staged baseline; SQL scripts have not been executed against a database.

## Release gate
Review the isolated Preview, run the browser/device tests, approve both staged SQL scripts separately, verify allowed events in an isolated DB, and only then release the exact reviewed commit and verify the production alias. No real test booking or production modification is authorized by this preview release.

## Supplementary isolated QA
The protected Vercel Preview was manually exercised in Chrome: unavailable slot, other-venue alternative, actual overnight date, two-hour total, inline invalid fields, Arabic digits, simulated submission, and repeat booking. No live request was sent. The branch includes an opt-in-by-branch GitHub Actions regression workflow on a standard hosted runner and isolated PostgreSQL 17.6 service, with synthetic fixture tables and no project secrets. It tests execution of exact staged functions, guarded rollback and slot/analytics behavior; it does not reproduce the full Supabase policy/trigger environment. Physical mobile layout and full production-equivalent database integration remain separate release gates.
