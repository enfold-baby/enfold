# Feature status — what's built

> **2026-12-19** · Enfold **`1.2.0+30`** · Drift **v17** · [Store release status](../todos/STORE_RELEASE.md) · Build 30 is live on Google Play and the App Store. CSV, multiple profiles, solids and feedback need an API deployment. Drift v17 is unreleased.

## App shell

| Tab | Screen | Status |
|---|---|---|
| Today | Quick log tiles, summary, recent, **active sleep banner**, growth/meds shortcuts, pregnancy shortcut while expecting | ✅ |
| Logs | Hub + per-type lists, filters, period bar, active sleep banner, 10-at-a-time Load more. [Timeline](#daily-timeline) and [Trends](#trends) available in 1.2.0 | ✅ |
| Learn | 25 cards, search/filter, triage flow, **Sources section with citations on every card** (App Review 1.4.1) | ✅ |
| Settings | Account, caregiver, partner, profile, pregnancy link, export, units, time, awake time, **language**, theme, legal, delete account | ✅ |

**Not a tab:** Pregnancy is a full-screen route (`/pregnancy`) from Settings, Today (while expecting), and the Add sheet.

**Add FAB:** Center-docked on Today / Logs / Learn / Settings (and Learn articles). Nested log lists and Growth keep their own add button. Sheet: feed, diaper, sleep, meds, pumping, solids, tummy, growth, + pregnancy when expecting.

**Onboarding:** first-run flow (pregnancy vs baby born) → `lib/features/onboarding/`

## Logging

| Type | Quick log | Detailed form | List + filter | Sync |
|---|---|---|---|---|
| Feed | ✅ live breastfeeding timer and [quick bottles](#quick-bottles) (build 30) | ✅ breast / pumped bottle / formula | ✅ | ✅ create + edit + delete |
| Diaper | ✅ | ✅ wet/dirty/consistency | ✅ | ✅ create + edit + delete |
| Sleep | ✅ | ✅ start / end **or still sleeping** (backdated start OK) | ✅ | ✅ create + edit + delete |
| Medication | ✅ Today tile + FAB + daily reminder | ✅ presets (vit D, etc.) + optional daily ping | ✅ | ✅ create + edit + delete |
| Pumping | — FAB | ✅ volume/side | ✅ | ✅ create + edit + delete |
| [Solids and allergens](./SOLIDS.md) | Today and Add | Food, allergen tags, observation, time and notes | Search, food, allergen and possible reactions | Awaiting API deployment |
| Tummy time | — FAB | ✅ duration | ✅ | ✅ create + edit + delete (as `note`) |

**Also:** soft delete + restore (30-day copy on UI; check `log_retention.dart`), imperial/metric display.

**Date pickers:** care logs clamp to **3 years back** … **tomorrow** (`LogDateBounds`). Pregnancy due/appointments stay today-or-future while expecting.

**Sync:** create / edit / delete push when signed in; pull reconciles partner changes.

## Multiple babies and twins

Implemented in English and Romanian for the next release. [Scope and release checks](../todos/MULTI_CHILD.md).

- Tap the name on Today or open Settings to add a baby. The birthday shortcut copies only the date. Each device remembers its own selection. Logs and Growth also offer a switcher when there are siblings.
- Switching keeps each child’s timers running. The picker shows which babies are sleeping or nursing. Home screen logging shortcuts ask which baby. Optional lock screen timers show the selected profile without a name.
- Each baby has separate history, summaries, Trends, Timeline, growth, milestones, medication routines and exports. The family shares profiles and synced entries. Medication routines stay on the device.

## Today screen extras

- The Feed, Diaper and Sleep tiles show the most recent completed entry across calendar days.
- Diaper offers Wet, Dirty or Both with six seconds to undo the new entry.
- The breastfeeding timer starts from Feed on Today or in Feed logs. Running and paused feeds appear on Today and in Logs. The timer stores elapsed time on each side and the current segment start in the existing feeding record. Finish adds it to history and reports at its original start time. A partner can see the live timer after sync.
- Build 29 passes `include_live_nursing=true` to `GET /v1/care-events`. The production API hides unfinished feeds from older clients and waits until Finish to notify a partner.
- The sleep shortcut starts a new sleep with one tap.
- Day summary cards (feeds, diapers, sleep minutes: clipped to the calendar day, includes in-progress sleep even if it began yesterday)
- **Sleeping now** banner with elapsed time + Wake up
- Recent log list with attribution when partner linked
- “While you were away” / “Cât ai lipsit” shows unread entries from linked caregivers in the past 24 hours, including overnight sleep, feeds and bottle volumes, diapers, medication, pumping, tummy time and the latest note. The people icon opens the full list with names, times, notes and sync status.
- Gentle partner nudge banner (dismissible per session)
- Auto-sync on open when signed in
- PDF export shortcut in app bar (confirm, then share)
- Pull-to-refresh sync
- Pregnancy week shortcut while expecting
- Daily vitamin reminder on the meds card (“not logged yet” / time + Given)

## Quick bottles

**Build 30** · Open **+ Bottle** or **+ Biberon** on Today or in Feed history. Tap an amount to log it now. The Feed tile still opens history, and holding it opens the full form.

- Pick Formula / Formulă or Expressed milk / Lapte muls. The picker starts with the latest bottle’s milk type, defaulting to formula. The first amount with the history icon repeats the last volume for that milk. Other shortcuts favor frequently used amounts, with the most recent first on ties.
- The picker reads up to 30 completed bottles for the current baby when opened. Local history reflects edits, synced bottles and Undo on the next open. Direct nursing, pumping, future and deleted entries stay out.
- Initial shortcuts are 60, 90, 120 and 150 ml or 2, 3, 4 and 5 US fl oz. Custom volumes accept whole ml or decimal fl oz with a comma or period. Repeating an amount keeps the original ml even if the display rounds it. The full form carries over the milk and typed amount.
- Quick bottles and diapers share six-second Undo. The new entry is stored locally and held out of live sync while the action is available. Undo targets its ID. An active nursing timer continues independently. No database or API change.

## Daily timeline

**Build 30** · Logs → Timeline / Jurnal → Cronologie. Use the date picker or arrows to browse up to three years of care. The Today button returns to the current date. Tap a category to filter entries or tap it again to see them all. List filters stay independent.

- Bars show sleep from start to wake or the current time. They stop at local midnight and continue on the next day. The entry keeps its original dates and full duration. The axis follows local clock changes.
- Dots mark the recorded times of feeds, diapers, medications, pumping and tummy time. The chronological list gives each entry its own details, including any recorded duration. Overlapping records stay separate. Unstructured notes and deleted rows are excluded.
- Tap a saved entry to edit or delete it. Live sleep and nursing open their existing controls. A nursing session that started on a previous day remains reachable on Today’s timeline.
- Local records work offline and update when a partner edit arrives. Browsing an older day requests shared history from that day once navigation settles. Pull down to retry. No database or API change.

## Trends

**Build 30** · Logs → Trends / Jurnal → Tendințe. The original list and its date and type filters remain independent.

- Seven or thirty local calendar days. Tap or drag across bars, step between dates, or tap a table row to change the chart. The table shows the selected day and the period total. The average includes only days with a value for that metric, including today so far.
- Sleep merges overlapping intervals, splits them at local midnight and counts an active sleep up to now. Night hours are 19:00 to 07:00. Naps are completed sleeps starting during the complementary daytime window. Mean session length uses whole completed sleeps ending in the period.
- Feeds count only completed entries. Direct nursing uses the measured left and right durations. A combined manual duration stays unsplit. Formula and expressed milk contribute to bottle volume. Pumping is separate. Both volumes follow the chosen units.
- Diaper categories are mutually exclusive. Pumping and tummy time include session counts. Soft-deleted entries and unstructured notes stay out of Trends.
- Opening, resuming or refreshing Trends requests 30 days of partner care history through the existing API. Normal foreground sync retains its short window. Local charts work offline. No schema change.

## Store updates

- English and Romanian users see an optional sage card below Quick actions on Today when their store offers a newer version. **Update** / **Actualizează** opens the official listing. A successful handoff resets the 24-hour wait. A failed handoff leaves the action available.
- **Remind me later** / **Amintește-mi mai târziu** hides the card for seven days, including across restarts and releases. Only a UTC deadline is saved in local secure storage. No account or care details are sent for this check.
- **Settings → About → Check for updates** / **Setări → Despre → Verifică dacă există actualizări** runs a fresh check even during a reminder. A missing or unreadable store response gives a retry message there and stays silent on Today.
- Automatic checks run at most once per 24 hours on store release builds. The first session, widget and notification launches, open or paused timers, editing, quick saves and diaper Undo take priority. Debug, TestFlight and unknown install sources skip automatic prompts.
- Android checks the device's eligible version code with Play In-App Updates. iOS checks the App Store listing for the StoreKit storefront, matching the app ID, bundle ID, minimum OS and numeric marketing version. The app opens the store and leaves installation to the user.
- [Device verification and the archived beta flow](../todos/APP_VERSION_UPDATE.md). A build containing this feature must reach users before it can announce a later release.

## Lock screen timers and widgets

- Add the Enfold widget on either platform to open the feed and sleep forms, the quick diaper picker with Undo, or the nursing side picker. An active sleep or nursing shortcut returns to Today.
- **Settings → Lock screen timers** / **Setări → Cronometre pe ecranul de blocare** is off by default. Turning it on shows elapsed times and nursing side on the widget and lock screen. No names or notes are included. Disabling it leaves the original care records running.
- iOS has a medium home screen widget, a rectangular lock screen widget on iOS 16+, and Live Activities on iOS 16.2+ including Dynamic Island on supported devices. [Apple limits Live Activities to eight active hours](https://developer.apple.com/documentation/activitykit/displaying-live-data-with-live-activities). The in-app timer keeps running.
- Android uses a four-button launcher widget and a quiet notification per active timer. The phone must allow notifications and lock screen content.
- Controls open the app to pause, resume, switch sides, finish or wake up. A partner’s nursing timer is read-only. Native clocks count from saved timestamps. Partner changes appear after the existing sync runs.
- **iOS signing** was verified for build 29. Both `baby.enfold.app` and `baby.enfold.app.CareWidgets` use `group.baby.enfold.app.care`. Keep that App Group in both distribution profiles. The release script signs the embedded extension before the app.
- **Device QA** covers widget installation, shortcuts from a cold start, Romanian labels, a paused feed, overlapping timers, permission denial, and clearing the system displays after finish or opt-out.

## Learn

- **25 cards** in `content/cards/` (manifest v1)
- Card detail + medical disclaimer
- Triage decision trees (green / yellow / red)
- Search and category filter
- **Pending:** formal physician review → [todos/CONTENT_REVIEW.md](../todos/CONTENT_REVIEW.md)

## Growth

- Weight / length / head measurements
- **Trend chart** of measurement history (toggle metrics; imperial/metric). Not WHO percentile curves.
- WHO-style milestone checklist (achieved toggle + pick/change date)
- Growth screen + add measurement form
- Today shortcut card

## Partner & sync

| Capability | Status |
|---|---|
| Magic-code auth | ✅ SES first (`noreply@enfold.baby`); Graph fallback |
| Family invite code + join | ✅ |
| Leave family | ✅ confirm, then clear local partner data |
| Bidirectional care-event sync | ✅ create + edit + delete + pull |
| Last logged by (`· you` / partner name) | ✅ |
| Caregiver profile (role · name) | ✅ Settings → `PATCH /v1/auth/me` |
| Account switching isolation | ✅ upload local vs start fresh + clear on sign-out |
| In-app account deletion | ✅ Settings + `DELETE /v1/auth/me` |
| Partner handover | ✅ Local read state for each account, baby and family. Late entries and edits reappear. Offline summaries use cached membership and show a warning. |
| Gentle in-app nudge | ✅ opt-in |
| Activity push (FCM) | ✅ Android + API. iOS needs APNs `.p8` |
| Foreground updates | [Faster partner sync](#faster-partner-sync) in build 30. Build 29 checks about every 45 seconds. |

### Faster partner sync

- Linked caregivers get a read-only check for recent care about every 10 seconds while the app is active. Foreground FCM messages tagged `partner_activity` prompt a fresh authenticated pull after a 350 ms debounce. The payload provides no log data. No notification permission is required for periodic checks.
- Full sync still runs on writes, manual refresh, opening and resuming, and roughly every 45 seconds in the foreground. This covers pending uploads, growth and membership changes. Concurrent requests share a follow-up that keeps the widest requested history.
- Interrupted sync retries after 5, 10, 20 and then 45 seconds while open. A successful retry resumes the regular schedule. Today, Partner sharing and Partner handover explain automatic refresh and recovery in English and Romanian.
- Incomplete downloads cannot trigger deletion reconciliation. Unchanged rows skip database writes. Pending edits, deletions and Undo stay protected. A partner’s restore makes a previously synced deletion visible again. Sign-in waits for the account switch decision before syncing.
- Tested against an in-memory HTTP service with two independent Drift databases. Physical push delivery, backgrounding and reconnects on two phones remain release checks. No API or schema changes.

## Settings modules

| Section | Status |
|---|---|
| Account (magic code, switch dialog, sign-out, delete) | ✅ |
| Caregiver profile (Mom/Dad/name for attribution) | ✅ |
| Partner sharing (invite/join/leave) | ✅ |
| Partner notifications (When partner logs) | ✅ FCM |
| Evening check-in (no logs today) | ✅ local, off by default |
| Daily vitamin reminder | ✅ one time of day, local ping, no streak. 2×/day later |
| Baby profiles (name, birth date, preemie) | Multiple profiles in Drift v17, awaiting release |
| Pregnancy (due, kicks, appointments) | ✅ link to full-screen route |
| [Care history CSV](./CSV.md) | English and Romanian export, template and reviewed import. Awaiting release. |
| 7-day PDF export | ✅ confirm dialog, then share |
| Metric / imperial units | ✅ |
| Time (12-hour AM/PM / 24-hour) | ✅ default 12-hour |
| Theme (system / light / dark, persisted) | ✅ dark secondary AA |
| [Feedback and store reviews](./FEEDBACK.md) | Private form, review link and optional prompts in both languages. Awaiting release. |
| About + legal (privacy / terms URLs) | ✅ |
| Language (Device / English / Romanian) | ✅ gen-l10n, 855 strings, per device. See [I18N_RO.md](../todos/I18N_RO.md) |

## Local database (Drift v17)

| Table | Purpose |
|---|---|
| `babies` | One row per child with a server link and pending edits |
| `care_events` | Unified log mirror of VPS `care_events` |
| `pregnancy_profiles` | Due date, kick count |
| `pregnancy_appointments` | Appointment notes |
| `app_settings` | Onboarding, units, 12/24-hour clock, partner toggles, theme_mode, last_signed_in_user_id, care_reminders_enabled, show_awake_time, language_tag, active_baby_id |
| `growth_measurements` | Weight/length/head |
| `milestone_achievements` | Milestone done dates |
| `medication_routines` | Local daily vitamin reminder (name, clock time). Not a repeating log. |

Sleep in-progress is stored in `care_events.details_json` (`sleep_in_progress`, `sleep_start`).

## API (`https://api.enfold.baby`)

| Endpoint | Used by |
|---|---|
| `POST /v1/auth/magic-code/*` | App sign-in |
| `GET/PATCH/DELETE /v1/auth/me` | Profile + account deletion |
| `GET/POST /v1/children` | Baby sync. Sibling discovery, idempotent creation at `/additional` and edits via `PATCH /v1/children/{id}` await deployment. |
| `POST /v1/feedback` | Private messages to support, optional email and rate limits. Awaiting deployment. |
| `GET/POST/PATCH/DELETE /v1/care-events` | Log sync. Meal support through `include_solids=true` awaits deployment. |
| `POST /v1/care-events/import` | Append up to 50 completed logs without partner alerts. Pending deployment. |
| `GET /v1/families/me` | Partner info |
| `POST /v1/families/invites` | Create invite |
| `POST /v1/families/join` | Join family |
| `POST /v1/families/leave` | Leave family |
| `POST /v1/devices` | FCM token |
| `POST /v1/devices/unregister` | Toggle off |
| `POST /v1/beta-requests` | Landing launch-notify form |
| `GET /v1/app-version` | Sideload version check (install path unwired) |

**VPS:** host, user and directory in the private ops env (`~/Documents/enfold/ops/ops.env`)  
Containers / Postgres role stay **bloomdue** (do not rename).

**Mail:** SES live from `noreply@enfold.baby` · Graph fallback · SMTP broken (535) (`todos/SES_MAIL.md`)

**Client:** `lib/services/api/enfold_api_client.dart` (`EnfoldApiClient`).

## Landing (`https://enfold.baby`)

| Asset | Status |
|---|---|
| Marketing redesign | ✅ |
| Privacy `/privacy/` · Terms `/terms/` | ✅ |
| Store links | ✅ App Store and Google Play |
| Open startup `/open/` | ✅ |
| Product roadmap `/roadmap/` | ✅ |
| **Help / village** `/support/` | ✅ share, plant-a-moon, credits |
| `/help/` | ✅ redirect → `/support/` |
| `due.enfold.baby` | ✅ Live |
| Cookie banner | ❌ not needed (Simple Analytics) |

## Push

- `FirebaseFcmTokenSource` + `POST /v1/devices`
- Firebase project **enfold-28c4e** (gitignored client files)
- Backend FCM HTTP v1; service account at `/app/secrets/firebase-sa.json`
- Android notification icon `ic_stat_enfold`, channel `partner_activity`
- Sideload APK `1.0.0+20` on Desktop includes Android config + daily vitamin reminder
- iOS: plist in Xcode resources; **APNs auth key still needed** to actually deliver

## Languages

| Piece | Status |
|---|---|
| Setup | ✅ `flutter gen-l10n`, `l10n.yaml`, `lib/l10n/app_en.arb` + `app_ro.arb` (855 keys, generated output gitignored) |
| Device default | ✅ Romanian device → Romanian, anything else → English |
| Settings override | ✅ Device / English / Romanian, per device, stored in `app_settings.language_tag` |
| Notifications | ✅ through `appL10nProvider`; iOS categories follow the device language (registered once per launch) |
| Visit PDF | ✅ follows the app language |
| Learn cards | 🔲 English on purpose until a clinician reviews a medical translation |
| Native check | 🔲 Raul and Oana still to read the Romanian draft |
| Website `/ro/` | 🔲 not started |

**Stays English because it is stored or sent:** caregiver role values (`Mom`, `Dad`, …) inside `display_name`, medication category values, milestone keys, medication preset ids.

## Tests & tooling

| Suite | Notes |
|---|---|
| Unit + widget | `test/`, 386 passed and one skipped, including private feedback, review timing, solids, allergen filters, twin profiles, bilingual CSV transfer, the daily timeline, two local partner databases, quick bottles, Trends, store checks and reminders, lock screen controls, partner handover, nursing timers, quick diaper Undo, contrast, sleep-in-progress, FAB, date bounds, 12/24-hour clock, daily vitamin reminder, edge-to-edge system bars, Romanian UI |
| Backend | `backend/tests/`, 52 passed, including feedback delivery, rate limits, meal validation, batch import, compatibility with older clients and nursing notifications |
| Integration | `integration_test/` — app, account-switch e2e, demo screenshots |
| Store screenshots | Submitted localized Flutter renders with sample data for iPhone, iPad and Android phones |

## Infra

| Asset | Status |
|---|---|
| Landing container | ✅ prod |
| API container | ✅ prod |
| Postgres / Redis | ✅ prod |
| FCM service account volume | ✅ `./backend/secrets:/app/secrets:ro` |
| GitHub | public since 2026-09-17; ARB files exist, so translation PRs are possible |
