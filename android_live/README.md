# Family Finance 360 — Live Auto-Updating Android Shell (`android_live/`)

This lightweight native Android APK (**~0.82 MB**, package `com.familyfinance360.app`) connects securely to the cloud deployment (`https://family-finance-360-frontend.onrender.com`) so **users install the APK once and never have to reinstall `.apk` files again** for app updates.

## How Zero-Reinstall Updates Work
1. Developer pushes changes to GitHub `origin main`.
2. Render automatically rebuilds `frontend/` and `backend/` (`render.yaml`).
3. Vite generates `live-version.json` with a unique `buildId` (`Cache-Control: no-cache`).
4. Whenever a user opens the Android app, resumes it from the background, or keeps it open (`45s` check), `MainActivity` and `liveUpdater.ts` detect the new `buildId`, purge WebView cache, and automatically reload into the updated release while preserving login sessions.

## Included Native Android Capabilities
- **PhonePe / UPI Date-Wise Screenshot OCR**: `window.AndroidApp.pickAndScanScreenshot()` opens the device Gallery and runs Google Play Services ML Kit OCR on-device cleanly with zero storage permissions required.
- **CSV & Backup Sharing**: `window.AndroidApp.shareTextFile()` exports Bank Statements, Transaction CSVs, and Database JSON backups through Android's native Share / Files sheet.
- **Database Restore Picker**: Standard `<input type="file">` uses Android's native `ACTION_GET_CONTENT` file chooser.

## Rebuilding the APK Locally
```powershell
cd android_live
.\gradlew.bat assembleRelease
```
Output APK: `android_live/app/build/outputs/apk/release/app-release.apk`
