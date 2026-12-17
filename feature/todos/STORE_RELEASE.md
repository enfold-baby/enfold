# Enfold store releases

## 1.1.0 · Build 29 · 17 December 2026

The previous production version on both platforms was 1.0.2 (28). Check the consoles for the latest review decisions before uploading again.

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
