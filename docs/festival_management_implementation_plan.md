# Festival Management: implementation plan

**Status:** Festival calendar and bundled seasonal icon support are implemented locally; Firebase resources have not been deployed.  
**Prepared:** 16 December 2026  
**Source:** [Balaji Points Festival Management specification](./Balaji_Points_Festival_Management.pdf)

## Goal

Build a reusable annual Tamil Nadu and national festival calendar. A Super Admin
maintains annual dates, reviews and publishes them. The app then shows
English/Tamil greetings to all branches and member roles, sends scheduled
notifications, and can select a bundled seasonal app icon through Firebase
Remote Config. Hindi remains supported for app controls and other existing UI.

The current integration adds a static 47-occasion registry, draft/publish
callables, an isolated topic notification scheduler, Super Admin calendar
management, a compact 108 px home greeting card, and 20 bundled icon variants
from the supplied festival artwork. The original app icon remains the default.
Icon switching is disabled unless Remote Config enables it. All changes remain
local: no function deployment, calendar seed, Remote Config publication, topic
backfill, or production push has been run.

The earlier integration passed 75 Cloud Functions tests and 61 targeted
Flutter tests; Functions ESLint passed; the Firestore emulator confirmed
published reads are public while draft and published writes are denied.
Flutter analysis reported no errors (only existing informational lints).

For the supplied 20-icon update, 76 Cloud Functions tests, 28 selected Flutter
tests, and targeted Dart analysis passed. Source artwork hashes matched their
iOS and Android copies, and all 20 keys matched the calendar and native
registrations. The changed festival registry passed ESLint; full Functions
lint still reports unrelated JSDoc errors in daily-spin files. Android
resource processing recognized the icons, but the debug build was stopped
when available disk space reached about 197 MB. No APK, iOS build, or
native-device runtime test was completed.

The PDF labels its dates, timing, icon windows and visual style as proposed
defaults. Verify them before publishing a calendar. Do not seed unverified 2027
religious dates as final.

## Repository findings

- The app has a branch-specific Diwali celebration, not a general festival
  calendar. `diwaliCelebrationEnabled` currently gates Add Bill and opens a
  leaderboard/prize celebration. Keep that behavior separate; festival
  greetings must not pause bills or change prize/points behavior.
- `FCMService` already requests notification permission, saves/refreshed device
  tokens, displays foreground notifications and handles notification taps.
  Festival token changes now enroll or remove that token from `all_users`;
  Super Admin has a one-time backfill action for existing tokens.
- `NotificationCategory.festival` already exists. The app has `share_plus` and
  existing home-screen resume handling that can be reused.
- Cloud Functions already use Asia/Kolkata schedules and have a five-minute
  scheduled spin job. Festival sending should be a separate job so its failures
  and logs do not interfere with spins.
- Super Admin callable authorization currently checks the verified admin
  identity and Firestore profile. The PDF recommends a custom claim; align the
  new callable with the existing authorization contract, and decide separately
  whether claims will be introduced.
- Festival app-icon selection uses `firebase_remote_config`, bundled platform
  variants, and a native method channel. The existing primary icon and Android
  FCM notification icon are unchanged.
- `send_greeting` is an existing manual messaging feature, but manual campaigns
  are outside this calendar feature.

## Proposed architecture and data

Use server-only writes for draft publication and delivery state:

| Path | Responsibility |
|---|---|
| `functions/festival_master.js` | Version-controlled 47-entry master registry (12 deterministic dates, 35 annual dates). No Firestore seed is needed. |
| `festival_drafts/{year}` | Super Admin's editable annual draft: status, revision, dates, explicit skips and reasons, updater and timestamps. Callable-only access. |
| `festival_published/{year}` | Public-readable, self-contained snapshot for PIN-based members. A publish replaces the current year snapshot; historical rollback is not implemented yet. |
| `festival_notification_logs/{festivalId_date}` | Server-only delivery state, lease, attempts, FCM message ID, send time and error. Stable IDs and transaction leases suppress routine duplicate sends. |
| Remote Config | `festival_app_icons_enabled` (default `false`) gates icon changes; `festival_app_icon` (default `auto`) accepts `auto`, `default`, or one of the 20 bundled keys. |

Use `YYYY-MM-DD` civil dates and `Asia/Kolkata` as the sole date authority.
Represent fixed Gregorian dates and weekday rules as deterministic rules; keep
religious/variable observances as annual entries that must be verified. The
source describes 47 occasions (12 automatic rules and 35 annual date entries);
reconcile the master IDs and counts before writing the seed.

Keep published data small enough for a single Firestore document, and publish
the snapshot and revision metadata atomically. The server validates the year,
annual dates and explicit skip reasons before publishing. The registry and
snapshot are designed for public greetings only; PIN-based members do not have
Firebase Auth, so published reads are public while draft/log access remains
server-only. Record who published and when.

## Work plan

### 1. Confirm content and operating decisions

- Approve the initial calendar year and verify each annual religious date with
  reliable local calendars or official notices.
- Confirm which of the 47 occasions are enabled, and review English/Tamil
  greetings and notification titles/bodies.
- Confirm whether same-day occasions each send a push (PDF default), or should
  be combined into one notification. Show overlaps in the review screen either
  way.
- Approve the proposed 08:00 IST delivery time and catch-up window through noon.
- The brand-preserving icon artwork is bundled. Verify annual festival dates;
  app icons update at startup, not as a guaranteed background task.

### 2. Build the calendar and publish backend

- Implemented the version-controlled registry and date-rule helpers. Tests
  cover the 47-entry count, weekday rules, invalid dates and missing annual
  dates.
- Implemented server callables for fetching/saving drafts and publishing
  validated calendars, with the existing Super Admin guard and audit fields.
- Added public read-only published-calendar rules and deny-by-default draft/log
  rules. Firestore emulator checks confirmed published reads and denied client
  writes to draft and published documents.
- Transactional revision-conflict handling, historical rollback, and a rules
  emulator suite remain follow-up work.

### 3. Add Super Admin annual-calendar workflow

- Implemented a Festival Calendar destination, year selection, annual-date
  editing, explicit reasoned skips, draft save and publish validation.
- The screen shows all 47 dates; fixed dates are read-only. Search, date
  filters, greeting preview, overlap summary, and publish-history/rollback UI
  remain follow-up work.
- Publish and save errors are displayed. Drafts are not readable by members.

### 4. Add member greeting card

- Implemented a compact 108 px home carousel driven only by the public
  published snapshot. It uses Asia/Kolkata date keys and disappears on
  non-festival dates.
- The card selects English or Tamil copy from the app locale, supports the
  native share sheet, theme colors and accessibility labels. Firestore's local
  cache supports offline reads.
- Added minute-based date rollover refresh. Existing Diwali celebration,
  add-bill gating, rewards, and winner behavior are unchanged.
- Keep this greeting separate from the existing Diwali rank/prize popup and
  branch bill-pause setting. Decide separately whether that older event should
  continue to appear during a festival greeting.

### 5. Add topic notifications and reliable scheduling

- Implemented a separate 15-minute Asia/Kolkata schedule between 08:00 and
  12:45. It reads only the published snapshot and retries sends through noon.
- Implemented per-event transactional leases, bounded retries, delivery logs
  and FCM message IDs. FCM does not guarantee exactly-once device delivery.
- Added type-specific foreground and tap handling to route festival pushes to
  Home; other push types keep their existing handling.
- Token changes enroll/un-enroll one device, and a Super Admin callable can
  backfill existing `fcmToken` fields in batches. Permission eligibility and
  iOS APNs/Android production delivery still need staging verification.
- Respect opt-out/permission denial. Verify Android channels and iOS APNs
  credentials. Rich iOS notification images require a Notification Service
  Extension and are not assumed in the first delivery.

### 6. Add seasonal launcher icons

- Imported the 20 supplied 1024 px festival images into the iOS asset catalog
  and Android resources without altering the source artwork. The unchanged
  primary app icon is the 21st/default option. No artwork is downloaded at
  runtime.
- The bundled keys are `new_year`, `republic_day`, `independence_day`, `holi`,
  `deepavali`, `christmas`, `thai_pongal`, `bhogi`, `mattu_pongal`,
  `kaanum_pongal`, `tamil_new_year`, `thaipusam`, `maha_shivaratri`,
  `vinayagar_chaturthi`, `navaratri`, `ayudha_pooja`, `vijayadashami`,
  `karthigai_deepam`, `aadi_perukku`, and `vaikasi_visakam`.
- Implemented iOS alternate-icon registration and the iOS/Android native
  method-channel handlers. Android uses mutually exclusive launcher aliases;
  the primary icon and notification icon stay unchanged.
- The `festival_app_icons_enabled` master flag defaults to `false`.
  `festival_app_icon` supports `auto`, `default`, or one of the 20 supplied
  festival keys. In
  `auto`, the app reads the published calendar only when the feature is enabled,
  selects today's highest-priority supported event using Asia/Kolkata dates,
  and falls back to the primary icon if no matching event exists.
- Configuration or calendar fetch failures preserve the currently installed
  icon. Updates are checked during non-blocking app startup with a one-hour
  Remote Config minimum fetch interval; no server-side Remote Config values
  have been published.
- Native build and real-device/launcher verification remain outstanding. The
  app was not launched against the configured Firebase project.

### 7. QA, rollout and annual operations

- Add focused tests for calendar rules, draft/publish validation, schedule
  boundaries, leases/retries, same-day occasions, icon priority/fallback and
  localization.
- Test Firestore rules in the emulator and test FCM with a controlled staging
  topic and test devices. Never use production topic sends as a test.
- Run widget tests for narrow screens, large text, light/dark themes, Hindi and
  Tamil controls, offline fallback, app resume and date rollover.
- Test alternate icons on real iOS devices and multiple Android launchers.
- Roll out greeting, push and icon flags independently. Prepare verified annual
  dates and artwork before each year; monitor stale leases and failed sends.
  Provide a rollback to the last published revision without resending events.

## Indicative Firebase billing

This is an **incremental estimate for this feature**, not the total Balaji
Points Firebase bill. Prices and no-cost quotas below were checked on
16 December 2026; the actual bill depends on the project's region, billing
account, current app traffic and use across other projects.

| Service | Expected use and estimate |
|---|---|
| Cloud Scheduler | One new job runs every 15 minutes from 08:00 through 12:45 IST (about **20 invocations/day**). The first three jobs are free per Google billing account; each additional job is **$0.10 per 31 days**. The app already has two scheduled functions, so this should be the third if there are no other jobs sharing the billing account. |
| Cloud Functions | About **600 invocations/month** (20/day), well below the **2 million/month** no-cost invocation tier. Brief executions should also remain below the published compute allowances. |
| Firestore | About **20 published-calendar reads/day** from the scheduler, plus due-event log checks and member greeting reads. The icon feature adds a published-document read only when enabled in `auto` mode and not served from cache. The no-cost allowance is **50,000 reads/day, 20,000 writes/day, 1 GiB storage and 10 GiB monthly egress** for the default database. This quota is shared with the existing app. |
| FCM | No-cost for sending festival notifications. |
| Remote Config | No-cost up to **100,000 fetch requests/day**; avoid fetching on every screen render. |
| Artwork | Estimate assumes icons and greeting art are bundled with the app, so there is no Firebase Storage or image-egress charge. Remote artwork would add region-dependent storage/egress costs. |

For example, at **5,000 app opens/day**, one uncached calendar read per open
would be about 5,000 client reads/day plus roughly 20 scheduler snapshot reads
per day, before the few due-event log checks.

**Likely incremental cost for a small rollout: $0/month** while the existing
project remains within its no-cost allowances and the billing account's
Scheduler jobs fit within the first three. If the new Scheduler job is beyond
the account's free three, add **$0.10/month**. Firestore or other project-wide
usage above its free allowance is extra; for reference, the published default
Firestore rates are about **$0.03 per 100,000 reads** and **$0.09 per 100,000
writes** beyond free quota, with location-specific pricing potentially
different. Blaze billing is required for scheduled Cloud Functions even when
the feature's usage stays within no-cost quotas. Taxes, currency conversion and
the existing app's baseline bill are not included.

Sources: [Firebase pricing](https://firebase.google.com/pricing),
[Cloud Scheduler pricing](https://cloud.google.com/scheduler/pricing),
[Firestore pricing](https://cloud.google.com/firestore/pricing),
[Cloud Functions pricing](https://cloud.google.com/functions/pricing), and
[FCM documentation](https://firebase.google.com/docs/cloud-messaging).

## Dependencies and decision gates

1. Verified calendar content and approved greeting translations/artwork.
2. Decision on individual versus combined pushes when occasions overlap.
3. Confirmation that the current Super Admin profile guard is the intended
   authorization source, or a separately planned custom-claim migration.
4. Confirm whether every supported login method has Firebase Auth identity.
   The existing app also has PIN/session-based flows; verify published-calendar
   reads and topic subscription work for those users under the chosen rules.
5. Firebase billing, Cloud Scheduler availability, APNs setup and staging
   credentials before deployment.

## Acceptance criteria

- Fixed dates and weekday rules generate correctly, including leap years.
- An enabled variable occasion cannot be published without a verified date or
  an explicit skip reason; drafts are invisible to members.
- A publish is validated, revisioned and auditable; failed publication does not
  replace the active snapshot.
- Multiple same-day occasions render without layout overflow; ordinary days
  have no greeting-card gap.
- Members on all four roles and all branches see the correct published
  greetings; Super Admin alone edits/publishes annual dates.
- An event is not routinely resent on scheduler retries; notification opens
  Home, and permission-denied/offline cases remain usable.
- Icons use only bundled assets, obey overlap priority and restore the default
  on the next supported app execution after the window closes.
- Greeting, notification and icon features can each be disabled independently.

## Not included in this work

Annual artwork upload tooling, manual festival campaigns, branch targeting,
arbitrary downloaded launcher icons, changes to Diwali prize/bill-pause
behavior, and guaranteed background icon changes while the app is terminated.
