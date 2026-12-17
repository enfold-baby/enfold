# Store updates

[Implemented in English and Romanian](../features/STATUS.md#store-updates) on 2026-12-16. The client uses Google Play and the App Store directly. The old beta endpoint is independent.

## Verify with store builds

- [ ] On a Play internal track, use an account that owns the app. Install a release with this feature, then make a higher version code available to that account. Check both the eligible device and a device outside the rollout.
- [ ] On a physical iPhone, verify the App Store listing opens in the account storefront. Check with an older installed production release containing this feature once a newer compatible version is live. TestFlight skips the automatic card.
- [ ] Try the seven-day reminder across a restart and check manually from About. Verify that opening the store does not shorten the reminder. Exercise both languages and an offline device.

## Archived Android beta approach

The APK installer was removed. The following notes describe past operations only. The current mobile app never requests an APK or forces installation.

## Why this existed

Friends/family install Enfold via **sideload APK** until Play Store is live.  
The original plan was a calm “new version available” prompt that could **download + open the system installer**, same pattern as AD.

**Not** a substitute for Play/App Store after public launch (iOS never sideloads APKs this way). Play policy blocked `REQUEST_INSTALL_PACKAGES`, so the installer path was removed.

## Artsani pattern (summary)

| Layer | Behavior |
|---|---|
| **API** | Public `GET /api/app-version` → `{ version, build_number, download_url, force_update }` |
| **Upload** | Auth’d `POST …/upload` stores APK; `GET …/download` serves it |
| **Admin web** | Settings page: upload APK, toggle force update |
| **Mobile** | On shell open: compare local `PackageInfo.buildNumber` vs remote; dialog Update / Later |
| **Later** | Dismisses for this process only; re-checks next cold start |
| **Install** | Dio download → MethodChannel → Kotlin `ACTION_VIEW` + FileProvider |

## Historical beta implementation

### Backend (`backend/`)

- [x] `GET /v1/app-version` (public)  
- [x] `GET /v1/app-version/download` (public APK)  
- [x] `PUT /v1/app-version` via `X-Admin-Token`  
- [x] `POST /v1/app-version/upload` via `X-Admin-Token`  
- [x] State: `backend/app_version.json` · APK: `backend/uploads/enfold.apk`  

### Mobile

The original service, forced dialog and installer are retired. There is no installer permission in the current app.

### Landing / ops (minimal v1)

- [x] Script: `scripts/publish_beta_apk.sh`  
- [x] Document bump `pubspec` +N before each beta APK  

## Ops (local)

```bash
# After flutter build apk --release
APP_VERSION_ADMIN_TOKEN=dev-local-apk-admin \
  ./scripts/publish_beta_apk.sh \
  build/app/outputs/flutter-apk/app-release.apk 1.0.0 20
```

Sideload friends: copy `~/Desktop/enfold-1.0.0-N.apk`. There is **no** in-app install prompt.

## Out of scope for first ship

- Full admin UI polish  
- iOS OTA installs  
- Silent install without user confirmation (impossible on stock Android)
