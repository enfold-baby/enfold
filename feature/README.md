# Enfold — feature docs hub

> **2026-12-18** · Enfold `1.2.0+30` · Drift v16 · 335 Flutter tests passed, one skipped · 25 backend tests passed
> [Enfold 1.1.0](./todos/STORE_RELEASE.md) is available. [Trends](./features/STATUS.md#trends), [quick bottles](./features/STATUS.md#quick-bottles), [faster partner sync](./features/STATUS.md#faster-partner-sync) and [the daily timeline](./features/STATUS.md#daily-timeline) are in 1.2.0, awaiting release. See [remaining device checks](./SESSION.md).

Central index for what's built, what's next, and how to resume work.

| Doc | Purpose |
|---|---|
| [SESSION.md](./SESSION.md) | **Where we left off** — read first every new session |
| [PICKUP.md](./PICKUP.md) | Copy-paste prompts by topic |
| [MAINTAIN.md](./MAINTAIN.md) | How to keep docs current (end-of-session checklist) |
| [features/STATUS.md](./features/STATUS.md) | Implemented modules, screens, API, infra |
| [roadmaps/VERSION.md](./roadmaps/VERSION.md) | Current release and version history |
| [todos/README.md](./todos/README.md) | Pending work queue (prioritized) |

## Also read

| Doc | Location |
|---|---|
| Project kickoff & mission | [`START_HERE.md`](../START_HERE.md) |
| Brand, colors, build phases | [`BRANDING.md`](../BRANDING.md) |
| Learn card content | [`content/manifest.json`](../content/manifest.json) (25 cards, each with a `sources` list; license `content/LICENSE.md`) |
| Open source files | `LICENSE`, `LICENSE-NOTES.md`, `TRADEMARK.md`, `CONTRIBUTING.md`, `SECURITY.md` at the repo root |
| Root README | [`README.md`](../README.md) |

## Quick status

| Area | Status |
|---|---|
| App shell | ✅ 4 tabs (Today / Logs / Learn / Settings) + docked Add FAB |
| Time format | ✅ Settings: 12-hour (AM/PM) or 24-hour |
| Core logging (feed / diaper / sleep) | ✅ Still-sleeping + backdated start + date bounds |
| Lock screen timers and home screen widgets | ✅ [iOS and Android](./features/STATUS.md#lock-screen-timers-and-widgets), English and Romanian |
| Extended logs (meds / pump / tummy) | ✅ Daily vitamin reminder (one time of day) |
| Growth + milestones | ✅ History trend charts (not WHO percentiles) |
| Pregnancy | ✅ Full-screen route (not a tab) |
| Learn + triage (25 cards) | ✅ Physician review pending |
| Partner sharing + sync (create/edit/delete) | ✅ Leave family + caregiver profile |
| Partner handover, caregiver attribution and gentle nudges | ✅ |
| FCM activity push | ✅ Wired (Android client + VPS sender). iOS needs APNs key |
| Magic-code email | ✅ SES live from `noreply@enfold.baby`; Graph fallback |
| Landing + legal | ✅ Both store links are available |
| Help / support / credits | ✅ https://enfold.baby/support/ — Stripe links pending |
| Play upload path | ✅ Signed production bundle and localized screenshots submitted |
| Romanian i18n | ✅ English and Romanian interface and store copy. Learn articles remain in English |
| Stores | 1.1.0 on the App Store and Google Play. [1.2.0 submitted for review](./todos/STORE_RELEASE.md) |

## Continue work

Open [SESSION.md](./SESSION.md) → [todos/README.md](./todos/README.md). **Update markdown whenever we ship** ([MAINTAIN.md](./MAINTAIN.md)).
