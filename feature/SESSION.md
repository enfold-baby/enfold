# Last session

## 2026-12-20 · Enfold 1.3.0+31

[English and Romanian release notes](./todos/STORE_RELEASE.md) cover CSV transfer, multiple profiles, solids and feedback. The latest verified public version is 1.2.0. All four items remain under Next.

- Backed up PostgreSQL, checked the dump, retained the previous API image and applied migration 0007. Deployed the API and verified health, the new endpoints, compatibility flags and source hashes. Published and verified the [roadmap](https://enfold.baby/roadmap/), [Open summary](https://enfold.baby/open/#roadmap) and [privacy update](https://enfold.baby/privacy/).
- Google Play completed its automated checks. The production bundle and Data safety update are in review. Verified both sets of release notes. Full rollout after approval, managed publishing off. No supported devices lost.
- Apple validated build 31 with no processing warnings. The app and widget have English and Romanian resources, matching App Groups and distribution profiles. Verified both sets of notes and screenshots. The iOS review draft contains only this version. App Privacy requires a web sign-in to update the support data declaration before submission.
- Drift v17 · 386 Flutter tests passed, one optional screenshot test skipped · 52 backend tests passed. [GitHub CI passed](https://github.com/enfold-baby/enfold/actions/runs/50556169486). No physical phones were connected. Keep the [device checks](./todos/STORE_RELEASE.md) open.

Next, complete App Privacy, submit the iOS review draft and verify both public store rollouts before marking 1.3.0 shipped.

## 2026-12-19 · In-app feedback and optional store reviews

Implemented [private feedback and store reviews](./features/FEEDBACK.md) in English and Romanian. The eight items in the [work queue](./todos/README.md#after-110) are implemented. The first four are in 1.2.0. CSV, multiple profiles, solids and feedback remain under Next.

- Settings includes a private form, a separate store link and a switch for review requests. The store can be asked after seven days of use and a quiet return from Trends to List. The app allows one attempt per version and waits at least 180 days.
- Drift v17 · 386 Flutter tests passed, one optional screenshot test skipped · 52 backend tests passed. Android debug and iOS simulator builds passed. Verified 855 matching strings and Flutter renders in both languages and themes at 320 and 390 logical pixels with text up to 200%.
- Mail delivery and native review calls used test doubles. No messages or ratings were sent. No production API, database or mobile release. Website publishing is still pending because SSH authentication was unavailable. The roadmap and Open pages need both the solids and feedback updates. The privacy page source describes the new form and on-device preference.

Next, follow the [release checklist](./todos/STORE_RELEASE.md) for migration 0007, API deployment, privacy and store disclosures, and checks on physical phones.

## 2026-12-19 · Solids and allergen tracking

Implemented [solids and allergen tracking](./features/SOLIDS.md) in English and Romanian. Verified the previous 1.2.0 release on both the US and Romanian App Store pages on 19 December.

- The new diary tracks meals, 14 optional allergen groups, notes and observations separately for each baby. It supports offline use, partner sync, Timeline, Trends, handover and bilingual CSV files.
- Drift v17 · 373 Flutter tests passed, one optional screenshot test skipped · 40 backend tests passed. Android debug and iOS simulator builds passed. Checked both languages at 320 and 390 logical pixels, light and dark themes and up to 200% text.
- Updated the public roadmap and Open page sources. Publishing those two pages is pending because SSH authentication was unavailable.
- An isolated PostgreSQL run verified mixed app versions, family and sibling isolation, partner edits, CSV replay and deletion. No production API, database or mobile release for this work. Apply migration 0007 and deploy the profile, CSV and solids APIs before the [physical device and release checks](./todos/STORE_RELEASE.md).

Next in the [work queue](./todos/README.md#after-110) is in-app feedback and optional store review prompts.

## 2026-12-18 · Multiple babies and twins

Implemented [multiple babies and twins](./todos/MULTI_CHILD.md) in English and Romanian. Drift v17 · 362 Flutter tests passed, one skipped · 31 backend tests passed. Google Play has 1.2.0. Apple still lists 1.2.0 as Waiting for Review and 1.1.0 as available.

- Today and Settings support adding and switching babies. Logs and Growth include the switcher for siblings. Each caregiver’s selection stays on their phone. Timers keep running across switches.
- Android debug and iOS simulator builds passed. Verified narrow Flutter layouts in both languages, light and dark themes and up to 200% text. An isolated PostgreSQL test covered migration 0007, concurrent creation, retries, older app visibility and family isolation.
- Published only the [roadmap](https://enfold.baby/roadmap/) and [Open summary](https://enfold.baby/open/#roadmap) and verified both live sections against source. Multiple profiles and CSV remain under Next.
- No production API, database or mobile release for this work. Apply migration 0007, deploy the profile and CSV APIs and complete the [device checks](./todos/STORE_RELEASE.md) before the next release.

Next in the [work queue](./todos/README.md#after-110) is solids and allergen tracking.

## 2026-12-18 · CSV transfer

Implemented [CSV export and reviewed import](./features/CSV.md) in English and Romanian for a future build. Drift v16 · 351 Flutter tests passed, one skipped · 28 backend tests passed. Google Play shows 1.2.0 in both languages and Apple still reports Waiting for Review for 1.2.0. The iOS release remains 1.1.0.

- Settings now includes a date range, native file pickers, a template and a local preview of new, duplicate and invalid entries. Checked both languages in light and dark Flutter renders at 320 and 390 logical pixels and up to 200% text. Android debug and iOS simulator builds passed.
- A 1,000-row cross-language round trip and an offline retry passed. An isolated PostgreSQL 16 run verified batch replay, family isolation and full rollback on an ID conflict.
- No API or app deployment. Deploy the authenticated import endpoint before distributing a new mobile build. Follow the [physical-device checks](./features/CSV.md#release-checks).
- Published only the [roadmap](https://enfold.baby/roadmap/) and [Open summary](https://enfold.baby/open/#roadmap) and verified both live sections against source. CSV remains under Next.

Next in the [work queue](./todos/README.md#after-110) is support for multiple babies and twins.

## 2026-12-18 · Enfold 1.2.0+30

Drift v16 · 335 Flutter tests passed, one skipped · 25 backend tests passed. [Release notes in English and Romanian](./todos/STORE_RELEASE.md). The last verified store version is 1.1.0+29.

- Apple validated the signed app and widget and confirmed Waiting for Review. Google Play confirmed the production submission for 100% rollout. Both stores are set to release automatically after approval.
- No backend or database change. Physical device verification of overnight timers, shared edits, offline recovery, bottle Undo and the update prompt from build 29 is still open.
- The four features remain under Next until store availability is verified. Published only the [roadmap](https://enfold.baby/roadmap/) and [Open summary](https://enfold.baby/open/#roadmap) and verified both live sections against source.

## 2026-12-18 · Daily timeline

Enfold 1.1.0+29 remains the store release. Drift v16 · 335 Flutter tests passed, one skipped · 25 backend tests passed. The [daily timeline](./features/STATUS.md#daily-timeline) joins Trends, quick bottles and faster partner sync in the next build.

- Open **Logs → Timeline** or **Jurnal → Cronologie**. Pick a date, filter by tapping a row, and open an entry for its actions. Overnight sleep appears on both days.
- Checked English and Romanian Flutter renders for iOS and Android at 320 and 390 logical pixels, light and dark themes and text scaling up to 200%. Before release, check a real overnight timer and a partner edit on physical devices.
- Published only the [roadmap](https://enfold.baby/roadmap/) and [Open summary](https://enfold.baby/open/#roadmap) and verified both live sections against source. Timeline remains under Next, awaiting release. No API or store deployment.

Next, [CSV export and import](./todos/README.md#after-110) with a preview and duplicate checks.

## 2026-12-18 · Faster partner sync

Enfold 1.1.0+29 remains the store release. Drift v16 · 325 Flutter tests passed, one skipped · 25 backend tests passed.

- [Faster partner sync](./features/STATUS.md#faster-partner-sync) joins Trends and quick bottles in the next build. Linked caregivers get foreground checks about every ten seconds and a refresh on partner messages. English and Romanian copy covers automatic refresh and retries.
- Two independent local databases and a simulated service verified Undo, offline catch-up, edits, deletion, restore and live nursing. Before release, check two physical phones with notifications on and off, confirm background and resume behavior, and interrupt one phone’s connection.
- Published the [roadmap](https://enfold.baby/roadmap/) and [Open page](https://enfold.baby/open/#roadmap) and verified both against source. Faster sync remains under Next, awaiting release. No API or store deployment.

Next, [visual daily timeline](./todos/README.md#after-110).

## 2026-12-18 · Quick bottle logging

Enfold 1.1.0+29 remains the store release. Trends and [quick bottles](./features/STATUS.md#quick-bottles) await a new build. Drift v16 · 307 Flutter tests passed, one skipped · 25 backend tests passed.

- Added **+ Bottle / + Biberon** on Today and in Feed history. Formula and expressed milk use the existing feeding records. Six-second Undo shares the diaper flow. No API, schema or store deployment.
- Checked English and Romanian Flutter renders for iOS and Android, light and dark themes, keyboard insets and text scaling up to 200%. On narrow layouts Save moves below the amount, and larger text gives Undo a separate line. Test with physical phones before release, including a partner sync during Undo.
- Deployed only the two landing page changes. Verified [Roadmap](https://enfold.baby/roadmap/) and [Open](https://enfold.baby/open/#roadmap) against source. Both features remain under Next until store availability is verified.

## 2026-12-17 · Trends in Logs

Enfold 1.1.0+29 is the current store release. Trends is implemented for a future build. Drift v16 · 295 Flutter tests passed, one skipped · 25 backend tests passed.

- Open **Logs → Trends** or **Jurnal → Tendințe**. Select 7 or 30 days, a category, a bar and a metric. Calculations use local entries and the wider partner refresh described in [feature status](./features/STATUS.md#trends).
- Verified English and Romanian Flutter renders, dark and light mode, narrow layouts, overlap, daylight saving time and historical edits. Physical two-phone testing remains open.
- Published and verified the [roadmap](https://enfold.baby/roadmap/) and [Open page](https://enfold.baby/open/#roadmap). Follow [AGENTS.md](../AGENTS.md) as priorities and release status change.
- The Apple release script reads the App Store Connect key and issuer identifiers from the environment or ignored local configuration. Release preflight passed. No store upload for Trends.

### Earlier on 17 December · Enfold 1.1.0 submission

`1.1.0+29` · Drift v16 · 284 Flutter tests passed, one skipped · 25 backend tests passed.

- Submitted the signed iOS app and widget and the Android production bundle. Apple subsequently marked build 29 ready for distribution. Google Play shows the new release notes. See [release notes and verification](./todos/STORE_RELEASE.md).
- Verified English and Romanian release notes, listings and screenshots. The captures use sample data. Registered the iOS widget, linked the shared App Group and verified both distribution profiles in the signed archive.
- Deployed the care events API change. Build 29 requests live nursing records. Older clients receive completed feeds only. Partner notifications wait until Finish. Verified production health and the new query parameter.

Check widgets, notifications and sync on two physical phones, including a partner on build 28. See [store update tests](./todos/APP_VERSION_UPDATE.md#verify-with-store-builds) for the next eligible release.

<details>
<summary>December 16 feature work before submission</summary>

## 2026-12-16 · Care logging, partner handover, widgets and store updates in English and Romanian

Enfold `1.0.2+28` · Drift v16 · 283 Flutter tests passed, one skipped · 24 backend tests passed. No release or deployment.

- Today shows the latest feed, diaper and sleep, plus one-tap sleep and quick diapers with Undo.
- The timer on Feed starts on either side, tracks separate durations, supports pausing and switching, and survives app restarts. Finish saves one feed at its start time. Editing the time or note retains the measured breakdown. Changing duration, mode or side replaces it with the manual entry.
- Partners see the timer after sync. The updated API defers the existing feed notification until Finish. Include the server change when releasing the timer.
- Linked caregivers see “While you were away” / “Cât ai lipsit” on Today. Tap it for new updates or the last 24 hours, including active timers and notes attached to care entries. The people icon reopens the summary after marking it read.
- Read state stays on each device, scoped by account, baby and family. Edits and late arrivals within 24 hours appear as new. The handover uses existing sync and needs no API or database change.
- Added home screen widgets and opt-in sleep and nursing timers. iOS uses WidgetKit, Live Activities and Dynamic Island. Android uses a launcher widget and quiet ongoing notifications. Controls open Enfold and check the active record before saving.
- Verified a nursing shortcut and Dynamic Island Pause on the iPhone simulator. Check the home screen widgets, Android notifications and signed iOS build before release. The Android emulator could not install its test helper. See [native setup](./features/STATUS.md#lock-screen-timers-and-widgets).
- Checked EN and RO in light and dark Flutter widget renders, including 320 logical pixels and enlarged text. Two-device sync and real push delivery still need device verification.
- Completed [item 6](./features/STATUS.md#store-updates). Today checks eligible store releases daily and offers a seven-day reminder. Settings → About works during a reminder. The store handles installation.
- Verified store eligibility and timing with simulated responses, plus EN and RO card layouts. The Android release bundle and iOS simulator app built locally. The version is unchanged and nothing was uploaded.

All six [ordered improvements](./todos/README.md#enfold-improvements-in-order) are implemented. Next, verify [store behavior on real releases](./todos/APP_VERSION_UPDATE.md#verify-with-store-builds) and finish the widget and two-device checks above.

</details>

<details>
<summary>Previous session and launch notes from September</summary>

**Date:** 2026-09-22 (app dev session, after the launch sessions on 21 and 22)  
**Version:** `1.0.2+28` · Drift schema **v16** · 223 tests passing  
**API:** `https://api.enfold.baby` · local `http://127.0.0.1:8282` (emulator `http://10.0.2.2:8282`)  
**Contact:** `support@enfold.baby`  
**Display:** Enfold (App Store name "Enfold: Baby Tracker") · bundle `baby.enfold.app`  
**Code:** public, https://github.com/enfold-baby/enfold (AGPL-3.0, see `LICENSE-NOTES.md`)

## Done this session

- **Build 1.0.2+28 prepared for both stores.** pubspec bumped from 1.0.1+27; it carries the
  overnight sleep fix that has been on main since 18 Sep. **Nothing uploaded or submitted.**
  `flutter build appbundle --release` succeeds and the bundle reads 1.0.2.
- **Android 15 edge-to-edge** (`lib/core/theme/system_ui.dart`): the app opts in explicitly
  with `SystemUiMode.edgeToEdge`, keeps both system bars transparent and flips their icons
  with the theme. Contrast enforcement stays on so 3-button navigation is readable over
  content. No `windowOptOutEdgeToEdgeEnforcement` anywhere. Bar insets were already covered:
  pushed screens wrap their body in `SafeArea` and the shell's `BottomAppBar` pads itself.
- **Romanian UI, whole pass.** `flutter gen-l10n` with `lib/l10n/app_en.arb` and `app_ro.arb`,
  **603 keys each, all translated**. Every screen converted: shell, Today, Logs hub, the six
  log forms and lists, Growth and milestones, Pregnancy, Onboarding, all of Settings, the
  Learn chrome, local notifications and the visit PDF.
  - Device language decides; **Settings → Language** forces Device / English / Romanian, per
    device, stored in `app_settings.language_tag` (**Drift v16**).
  - Strings outside the widget tree (notifications, sync errors) resolve through a new
    `appL10nProvider`.
  - Stored values stay English on purpose: caregiver roles inside `display_name`, medication
    category values and preset ids, milestone keys. Only their labels are translated.
  - **Learn card content stays English** until a clinician reviews a medical translation.
- Tests: 208 → 221. New: edge-to-edge overlay style, locale override parsing, the
  `language_tag` column, a Romanian rendering test, and a Romanian overflow check that pumps
  six screens at 320px and fails on a RenderFlex overflow. Widget tests now pump through a
  `localizedApp` helper that carries the delegates.

- **First phone round from Raul (23 Sep), two bugs fixed.** Pagination looked absent
  because `PaginatedColumn` also loaded on scroll and one fling tripped the listener
  several times (10 to 30 tiles in a single fling), so the button was never seen and
  Recently deleted, which sits after the list on the hub, kept being pushed away. Loading
  is explicit now. Second, "Greutate" wrapped as "Greutat" / "e" in the growth chart's
  segmented button; the new `SegmentLabel` scales long labels down instead of wrapping and
  is used on every segmented button with translated text. 223 tests.
- Release APK for sideloading is on Raul's Desktop with a test plan beside it.

## Where things stand

- **App Store: LIVE** on 1.0.1 (27), https://apps.apple.com/us/app/enfold-baby-tracker/id6811765288
- **Google Play: still in review.** Production 1.0.0+22 submitted 2026-09-12, no rejection,
  no policy flag. Support ticket filed 2026-09-22 (reply by email within 15 days). When 22
  goes live, promote **1.0.2+28 from main**, not internal 24.
- **Launch is done for now:** Product Hunt Wed 2026-09-23, X, dev.to. Reddit skipped;
  Peerlist, HN, Indie Hackers, LinkedIn parked with copy in `feature/todos/LAUNCH_COPY.md`.
- **FormKiosk iOS 1.0** (separate app, same Apple account) resubmitted 2026-09-22.

- **Screenshot pass on two emulators.** Created `enfold_phone_api36` and
  `enfold_tablet_api36` (Android 16, API 36, the level that enforces edge-to-edge), forced
  the app locale to Romanian with `adb shell cmd locale set-app-locales`, and walked the app
  on both, light and dark. 24 screenshots in `~/Desktop/enfold-ro-screenshots/`. Edge-to-edge
  confirmed on screen; the language override switches live both ways. **Three bugs found and
  fixed:** dates stayed English (`ClockFormat` hardcoded `en_US`), the quick action tiles
  truncated in Romanian, and the log tile sync state ("on device") was never translated.

## Next up

1. **Native check on the Romanian.** Raul and Oana read it on a phone and fix what sounds
   stiff; it is one pass by Claude, not a native edit. Details in `feature/todos/I18N_RO.md`.
2. **Decide the clock default for Romanian:** Romania uses 24-hour, the app defaults to
   12-hour, so Romanian screenshots read "3:20 p.m.". Settings already offers both.
3. **Google Play:** wait for the ticket reply or approval, then upload 1.0.2+28 and put the
   Play badge on the site.
4. Oana's learn card sign-offs into the JSON as they arrive; the 13 milestone names are
   worth the same look.
5. Later: `enfold.baby/ro/`, Weblate or POEditor now that ARB files are public, original art
   for the two Adobe-derived illustrations, Riverpod 3 / go_router 18.

## Blockers / waiting on

- Google Play review (1.0.0+22), support ticket filed 2026-09-22
- FormKiosk iOS review (resubmitted 2026-09-22)
- Oana's card review
- Raul: rotate the VPS password (pasted in a chat on 2026-09-17; key auth already works)

## Quick resume

```
Read feature/SESSION.md, feature/PICKUP.md, feature/todos/README.md and ~/Desktop/LAUNCH-CHECKLIST.md (pickup at the top).
Enfold 1.0.2+28, Drift v16, 223 tests. App Store live on 1.0.1; Play still in review (ticket filed 2026-09-22); 28 is built but not uploaded.
Romanian UI is in (603 ARB keys, Settings > Language, learn cards stay English). Next: native check and screenshots for overflow.
Keep markdown current as we ship (feature/MAINTAIN.md). No em dashes. Public posts, logins and payments are Raul's keyboard.
```

</details>
