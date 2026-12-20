# Enfold store releases

## 1.3.0 · Build 31 · 20 December 2026

Build 31 adds CSV, multiple profiles, solids and private feedback in English and Romanian. Build 30 remains the latest verified public release.

| Store | Status | Release setting |
|---|---|---|
| Google Play | Automated checks passed. The production release and revised Data safety form are in review. Verified English and Romanian notes. | 100% rollout after approval. Managed publishing off. |
| App Store | Apple accepted the upload. Valid build 31, both sets of localized notes and screenshots, review draft ready. Confirm the new support data disclosure in App Store Connect before submitting. | Automatic after approval. |

- [x] Verify app and widget versions, distribution profiles, shared App Group, production push and native English and Romanian localization resources.
- [x] Verify Android upload certificate, bundle version, target SDK 36 and unchanged supported devices.
- [x] Publish the revised privacy policy, roadmap and Open summary.
- [ ] Update [App Privacy](https://appstoreconnect.apple.com/apps/6811765288/distribution/privacy) for voluntary feedback messages and optional reply addresses, then submit the iOS review draft.
- [ ] Verify public availability on both stores before moving the four features to Shipped.

- [x] Back up the database, apply Alembic `20261218_0007` and deploy the child profile, CSV batch, solids and feedback endpoints before distributing the app.
- [ ] Follow the [multiple profile checks](./MULTI_CHILD.md#release-checks) with a build 30 upgrade, two caregivers, offline logging, reminders and an older partner app.
- [ ] Follow the [CSV release checks](../features/CSV.md#release-checks) on iOS and Android, including cross-language files and shared history.
- [ ] Follow the [solids release checks](../features/SOLIDS.md#release-checks) including older partner clients and bilingual exports.
- [ ] Follow the [feedback and review checks](../features/FEEDBACK.md#release-checks) including email delivery, private drafts, opt-out and store links. Review the store data disclosures and publish the updated privacy page before release.
- [x] Assign version 1.3.0, build 31 and prepare English and Romanian release notes.

### English release notes

Switch between twins or siblings on Today. Each baby has a separate care history, timers and growth charts.

Keep a food diary, tag allergens and note possible reactions. See when you first and last logged each food.

In Settings, export your logs to CSV or preview entries before importing them. You can also send private feedback and choose whether to see review requests.

### Noutăți în română

Pe ecranul Azi poți trece de la un copil la altul, inclusiv între gemeni. Fiecare are propriul jurnal, cronometre și grafice de creștere.

În jurnalul alimentar poți marca alergenii și nota posibilele reacții. Vezi când ai notat prima și ultima dată fiecare aliment.

În Setări, exportă datele în format CSV sau verifică înregistrările înainte de import. Tot aici poți trimite feedback în privat și alege dacă vrei să primești solicitări de evaluare.

## 1.2.0 · Build 30 · 18 December 2026

Build 30 is available on both stores. This update adds Timeline, Trends, quick bottle logging with Undo and faster partner sync. No API or schema changes.

| Store | Status | Release setting |
|---|---|---|
| [App Store](https://apps.apple.com/us/app/enfold-baby-tracker/id6811765288) | Verified 1.2.0 on the US and [Romanian App Store](https://apps.apple.com/ro/app/enfold-baby-tracker/id6811765288) on 19 December 2026. | Automatic after approval |
| [Google Play](https://play.google.com/store/apps/details?id=baby.enfold.app) | Verified the new English and Romanian release notes on Google Play on 18 December 2026. | Full rollout after approval, managed publishing off |

- [x] Verify iOS app and widget versions, distribution profiles, shared App Group, production push environment and App Store validation.
- [x] Verify the Android bundle, upload certificate, version code 30, target SDK 36 and unchanged supported devices.
- [x] Verify English and Romanian release notes on both stores. Reuse the existing localized listings and screenshots.
- [x] Verify public availability on both platforms before moving the four features to Shipped.
- [ ] Check the [update reminder](./APP_VERSION_UPDATE.md#verify-with-store-builds) from build 29 on eligible devices. Check overnight sleep, a partner edit, offline recovery and quick bottle Undo on two physical phones.

### English release notes

See the whole day in Logs → Timeline. Tap a row to focus on sleep, feeds or other care. Open Trends to explore the last 7 or 30 days.

Log a bottle of formula or expressed milk from Today or Feed logs. Reuse a recent amount or enter your own. You have six seconds to undo.

Shared entries appear faster while Enfold is open, even with notifications off. If the connection drops, Enfold retries automatically.

### Noutăți în română

În Jurnal → Cronologie vezi întreaga zi. Atinge un rând pentru a vedea doar somnul, mesele sau alte activități. În Tendințe poți urmări ultimele 7 sau 30 de zile.

Notează un biberon cu formulă sau lapte matern muls din Azi sau din istoricul meselor. Alege o cantitate recentă sau introdu alta. Ai șase secunde pentru a anula.

Ce notează partenerul apare mai repede cât timp aplicația e deschisă, chiar și cu notificările oprite. Dacă se întrerupe conexiunea, Enfold reîncearcă automat.

## 1.1.0 · Build 29 · 17 December 2026

Build 29 followed 1.0.2 (28) and was verified live on both platforms.

| Store | At submission | Release setting |
|---|---|---|
| [App Store](https://apps.apple.com/us/app/enfold-baby-tracker/id6811765288) | Apple validated build 29 with its embedded widget. Waiting for review. | Automatic after approval |
| [Google Play](https://play.google.com/store/apps/details?id=baby.enfold.app) | Automated checks finished. Google confirmed the production bundle, new Romanian listing and refreshed English phone screenshots are in review. | Full rollout after approval, managed publishing off |

- [x] Verify the app and widget distribution profiles share the care App Group. Verify the signed Android bundle uses version code 29.
- [x] Verify both sets of localized release notes and screenshots. Today comes first on iPhone, iPad and Android phones. The captures use sample data.
- [x] Deploy the care events API change. Confirm production health and support for `include_live_nursing`. Older versions skip unfinished nursing sessions. Partner notifications wait until Finish.
- [x] Confirmed Apple marked 1.1.0 ready for distribution and the public Google Play listing displayed the new release notes.
- [ ] Verify both localized listings on store devices.
- [ ] On physical iOS and Android devices, check widget installation, timer controls, notification permissions, Romanian labels and a cold start.
- [ ] Check partner sync with one phone on build 28, then both on build 29. Verify a paused session, a single completed feed and a single partner notification.
- [ ] Verify the [store update reminder](./APP_VERSION_UPDATE.md#verify-with-store-builds) once a newer version is eligible. Build 29 is the first release that can show it.

### Signing future builds

Set `KEY_ID` and `ISSUER_ID` in the environment or in the ignored `ios/.env.signing` file, one assignment per line. Keep the corresponding private key in the local App Store Connect key directory. Never commit signing material.

### English release notes

See the latest feed, diaper change and sleep on Today. Start sleep with one tap or log a diaper change with Undo.

Time breastfeeding on each side, pause and resume, and see what your partner logged while you were away.

Add home screen widgets and turn on lock screen timers in Settings. You can also check for updates under About.

### Noutăți în română

Pe ecranul Azi vezi ultima masă, ultima schimbare de scutec și ultimul somn. Pornești cronometrul de somn cu o atingere și poți anula o schimbare de scutec notată rapid.

Cronometrezi alăptarea pe fiecare parte, poți lua o pauză și vezi ce a notat partenerul cât ai lipsit.

Adaugă widgeturi pe ecranul principal și activează cronometrele pe ecranul de blocare din Setări. Poți verifica dacă există actualizări în secțiunea Despre.

<details>
<summary>September 2026 launch history and first upload instructions</summary>

On 10 September the Play listing had an icon, feature graphic and four screenshots. Build 1.0.0+20 went to internal testing.

## Android Play checklist

| Item | Status |
|---|---|
| Application id | `baby.enfold.app` |
| Privacy policy | https://enfold.baby/privacy/ |
| Terms | https://enfold.baby/terms/ |
| In-app Privacy / Terms | Settings → Legal |
| In-app account deletion | Settings → Delete my account |
| Sideload installer permission | Removed |
| Upload keystore | `android/upload-keystore.jks` (gitignored) + `android/key.properties` |
| Play App Signing | Enable in Play Console — let Google generate the **app signing** key. Our JKS is the **upload** key only. |
| Feature graphic | `assets/brand/store/play-feature-graphic.jpg` (1024×500) |
| Phone screenshots | `assets/brand/store/screenshots/` (4 × 1080×1920, Pixel 8 emulator, reviewer family data), uploaded 2026-09-10. Regenerate after UI changes. |

## Build the Play AAB

```bash
flutter build appbundle --release
# output: build/app/outputs/bundle/release/app-release.aab
```

First Play Console upload:

1. Create the app with package `baby.enfold.app`.
2. Turn on **Play App Signing** and let Google generate the app signing key.
3. Upload the AAB signed with the local **upload** keystore.
4. Fill Data safety, content rating, privacy URL, screenshots.

Back up `android/upload-keystore.jks` and `android/key.properties`. Losing the upload key blocks later updates.

## iOS App Store

Done. 1.0.1 (27) approved and live on 2026-09-2x at https://apps.apple.com/us/app/enfold-baby-tracker/id6811765288 after two rounds: Guideline 2.1 information request (screen recording, answered 2026-09-15) and Guideline 1.4.1 (medical content needs citations; fixed with a Sources section on every learn card, build 27, 2026-09-17). Release flow: `./ios/release.sh --upload`, then swap the build on the version page and Resubmit; details in the iOS memory note and `~/Desktop/LAUNCH-CHECKLIST.md` 9b.

</details>
