# Todos — what to work on next

> Prioritized pending work. For implemented features see [features/STATUS.md](../features/STATUS.md).  
> The ordered list tracks current app work. The separate release queue below includes historical launch tasks.

## After 1.1.0

[1.3.0+31](./STORE_RELEASE.md) on 20 December 2026 · Google Play is reviewing the production release. Apple accepted the upload. Check App Privacy before submitting the iOS version.

Verified [1.2.0+30](./STORE_RELEASE.md) on Google Play on 18 December 2026 and the App Store on 19 December 2026.

1. [x] [Trends and statistics](../features/STATUS.md#trends) in English and Romanian. Available on Android and iOS.
2. [x] [Quick bottle logging with Undo](../features/STATUS.md#quick-bottles) in English and Romanian. Available on Android and iOS.
3. [x] [Faster partner sync](../features/STATUS.md#faster-partner-sync) in English and Romanian. Available on Android and iOS.
4. [x] [Visual daily timeline](../features/STATUS.md#daily-timeline) in English and Romanian. Available on Android and iOS.
5. [x] [CSV export and import](../features/CSV.md) in English and Romanian. API deployed, awaiting app release.
6. [x] [Multiple babies and twins](./MULTI_CHILD.md) in English and Romanian. Migration 0007 and API deployed, awaiting app release.
7. [x] [Solids and allergen tracking](../features/SOLIDS.md) in English and Romanian. API deployed, awaiting app release.
8. [x] [In-app feedback and optional store review prompts](../features/FEEDBACK.md) in English and Romanian. API deployed, awaiting app release.

## Enfold improvements, in order

1. [x] Show the most recent feed, diaper and sleep on Today.
2. [x] Log a diaper quickly with Undo.
3. [x] Live breastfeeding timer with left/right switching, pause and resume.
4. [x] Partner handover on Today with new updates, the last 24 hours and notes from shared care entries.
5. [x] [Lock-screen timers and widgets](../features/STATUS.md#lock-screen-timers-and-widgets) in English and Romanian on iOS and Android.
6. [x] [Gentle store updates](../features/STATUS.md#store-updates) in English and Romanian. Today offers Update or a seven-day reminder. Settings includes a manual check.

## Queue

| Priority | Item | Doc | Effort |
|---|---|---|---|
| ✅ | ~~No past dates while expecting~~ | [DATE_PICKER_NO_PAST.md](./DATE_PICKER_NO_PAST.md) | 2026-08-10 |
| ✅ | ~~Pull-to-refresh sync on Today~~ | — | 2026-08-10 |
| ✅ | ~~Account switching / local data isolation~~ | [ACCOUNT_SWITCHING.md](./ACCOUNT_SWITCHING.md) | schema v10 |
| ✅ | ~~Sync delete + edit to server~~ | [SYNC_UPDATES.md](./SYNC_UPDATES.md) | 2026-07-08 |
| ✅ | ~~FCM partner activity push (client + API)~~ | [FCM_PARTNER_PUSH.md](./FCM_PARTNER_PUSH.md) | Live 2026-09 |
| ✅ | ~~SES from noreply@enfold.baby~~ | [SES_MAIL.md](./SES_MAIL.md) | Live 2026-09-07 |
| ✅ | ~~4-tab shell + docked Add FAB~~ | — | 2026-09 |
| ✅ | ~~Growth history trend charts~~ | — | 2026-09 |
| ✅ | ~~Launch posts (PH, X, dev.to)~~ | [LAUNCH_POSTS.md](./LAUNCH_POSTS.md) | PH Wed 2026-09-23; others parked |
| 🟠 P1 | **Verify the next release on physical devices** | [STORE_RELEASE.md](./STORE_RELEASE.md) | Check CSV, profiles, timers, shared meals, feedback and native reviews |
| 🟠 P2 | **Romanian UI: native check** | [I18N_RO.md](./I18N_RO.md) | English and Romanian have 855 matching keys. Review phrasing and check for overflow on a phone. |
| 🟠 P2 | **Learn card physician review** | [CONTENT_REVIEW.md](./CONTENT_REVIEW.md) | Pack sent to Oana 2026-09-17 |
| 🟠 P2 | **Verify multiple profiles before release** | [MULTI_CHILD.md](./MULTI_CHILD.md#release-checks) | Check an upgrade and partner sync on two phones |
| 🟡 P3 | Replace Adobe-derived illustrations with original art | — | Then drop the carve-out in LICENSE-NOTES.md |
| 🟡 P3 | Riverpod 3 / go_router 18 / notifications 22 migration | — | Dependabot ignores majors on purpose |
| 🟢 P4 | Anonymous-first auth | [roadmaps/VERSION.md](../roadmaps/VERSION.md) | Medium |
| 🟢 P4 | iOS TestFlight + APNs key | [FCM_PARTNER_PUSH.md](./FCM_PARTNER_PUSH.md) | Apple Developer |
| 🟢 P4 | 2×/day + short med courses | [roadmaps/VERSION.md](../roadmaps/VERSION.md) | After daily vitamin reminder |

The app uses the App Store and Google Play. See [store verification and Android beta history](./APP_VERSION_UPDATE.md).

## How to pick up any item

1. Read [SESSION.md](../SESSION.md)  
2. Open [PICKUP.md](../PICKUP.md) if you want a copy-paste prompt  
3. Read the linked todo doc  
4. Run `flutter test` before and after  
5. On finish → [MAINTAIN.md](../MAINTAIN.md) — **always update markdown**

## Recently completed ✅

- Deployed migration 0007, the 1.3.0 API and the privacy update. Sent build 31 to Google Play for review and uploaded it to App Store Connect (2026-12-20).

- Added private in-app feedback, store links and optional native review requests in English and Romanian. Awaiting release (2026-12-19).
- Added meal logging, allergen histories and observations in English and Romanian. Awaiting release (2026-12-19).
- Verified 1.2.0 on the US and Romanian App Store pages (2026-12-19).
- Added separate profiles, timers and family sync for twins and siblings in English and Romanian (2026-12-18).
- Added bilingual CSV export, import review and duplicate checks for six care activities (2026-12-18).
- Submitted 1.2.0+30 for production review on both stores with English and Romanian release notes (2026-12-18).
- Added the daily timeline in Logs with category filters, overnight sleep and live updates in English and Romanian (2026-12-18).
- Added foreground partner refresh, automatic retries and shared restore handling in English and Romanian (2026-12-18).
- Added quick bottles with six-second Undo in English and Romanian (2026-12-18).
- Added Trends in English and Romanian and published the roadmap refresh (2026-12-17).

- Submitted 1.1.0+29 for production review on Apple and Google with English and Romanian release notes, listings and screenshots. Deployed compatibility for older phones during the rollout (2026-12-17).
- Romanian UI: gen-l10n + ARB, 603 strings in English and Romanian, device-locale default with a Settings override (Drift v16). Learn cards stay English (2026-09-22)
- Build 1.0.2+28: version bump, the overnight sleep fix, Android 15 edge-to-edge handling. Built locally, nothing uploaded (2026-09-22)

- Launch: Product Hunt scheduled (Wed 2026-09-23), dev.to article live, X follow-ups, TrustMRR page; copy for all platforms in LAUNCH_COPY.md (2026-09-21/22)

- Today sleep total clipped to the calendar day; overnight in-progress sleep stays on Today (2026-09-18, not yet in a store build)
- Learn card citations ("Sources" section, 53 verified links) after Apple's 1.4.1 rejection; build 27 approved, App Store live (2026-09-17)
- Open source: repo public under `enfold-baby/enfold`, AGPL-3.0, community files, CI, security features, org profile, site updated (2026-09-17)
- Backend auth abuse limits, JWT secret guard, Dependabot bumps deployed (2026-09-17)
- Stripe plant-a-moon links: 4 live + 4 sandbox Payment Links, supporters wall and galaxy live (2026-09-12)
- Daily vitamin reminder (one time of day, Today Given, local ping, no streak) — Drift v13, 2026-09-10
- 12-hour (AM/PM) vs 24-hour clock in Settings (Drift v12, 2026-09-09)
- Docs catch-up for working-tree UX (2026-09-09)
- 4-tab shell (Today / Logs / Learn / Settings) + center-docked Add FAB + quick-add sheet
- Growth measurement history trend charts
- Care-log date picker bounds (3 years back … tomorrow)
- Pull-to-refresh on Logs / Growth / Settings (not only Today)
- Leave family + caregiver profile (Mom/Dad/name)
- Today dark illustration (no multiply overlay), PDF confirm dialog, sleep start–end times, milestone date, evening check-in toggle (2026-09-08)
- SES from `noreply@enfold.baby` (eu-central-1) — Graph remains fallback (2026-09-07)
- Public site copy: no get-beta / download CTAs; launch-notify for Play then iOS (2026-09-07)
- Support page `/support/` — share, plant-a-moon, credits (2026-09-07)
- Sleep still-sleeping + backdated start; Today active-sleep banner
- Dark-mode secondary text contrast (WCAG AA)
- Magic-code Graph fallback (SMTP 535)
- FCM Android + iOS client files + VPS HTTP v1 sender (`enfold-28c4e`)
- Play blockers: upload JKS, no `REQUEST_INSTALL_PACKAGES`, in-app account delete, legal URLs
- Enfold rebrand (product-facing BloomDue gone; VPS user/paths stay bloomdue)
- Account switching isolation (Drift v10)
- Pull-to-refresh · open startup `/open` + `/roadmap`
- Landing legal pages + launch-notify form (Play soon, iOS shortly after)
- Sync delete + edit, partner attribution + nudge
- Growth, meds, pumping, tummy, 25 learn cards, soft delete
