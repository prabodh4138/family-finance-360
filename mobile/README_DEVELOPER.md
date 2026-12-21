# Family Finance 360 — Android App (Flutter / Dart) Developer & Update Guide

The `mobile/` application is a native Android app written in **Dart (Flutter)** with full feature parity alongside the Family Finance 360 FastAPI backend (Neon PostgreSQL):

- **Overview & Greeting Wishes**: Interactive time-of-day wishes, combined household balance, individual member balances, financial tips, category donut chart, and quick actions.
- **Bank Statement**: Date-range (`From` / `To`) statement with running balance per transaction, opening/closing totals, and native Android CSV export/share.
- **Transactions & Inline Categories**: Filter by type, member, category, and search query; record Income/Expense and add custom categories (including `Office (Sekura)`) inline.
- **Accounts & Transfers**: Manage bank/cash/wallet/card accounts, edit opening balances, and execute balance-validated transfers within or across family members.
- **Loans Ledger**: Record money lent/borrowed with calendar Loan Date & Due Date, auto account balance updates, and targeted repayment destination choices.
- **Budgets & Savings Goals**: Monthly category limits with overspend alerts and progress-tracked savings targets.
- **Multi-Family & Admin Controls**: Switch/create families, add members to target households with temporary passwords (mandatory password reset on first login), email OTP password recovery, JSON database backup/restore/reset, audit logs, and **Android Release Publisher**.

---

## How Developer Updates & Mandatory User Upgrades Work

Every API request sent by the Android app attaches two headers automatically (`mobile/lib/src/services/api_client.dart`):
- `X-App-Platform: android`
- `X-App-Version-Code: <integer build code from pubspec.yaml>`

### Backend Enforcement & Client Check Flow
1. On **app launch** and whenever the app **resumes from background**, `FamilyFinanceApp` calls `GET /api/v1/app/version-check?platform=android&current_version_code=<N>`.
2. On **every API call** (`SecurityAndRateLimitMiddleware` in `backend/app/main.py`), if `current_version_code < min_supported_version_code` or a newer **mandatory** release exists with `current_version_code < latest_version_code`, the backend rejects the request with HTTP **`426 Upgrade Required`** containing `update_info`.
3. When `force_update` is true, the Android app immediately replaces the active screen with **`UpdateRequiredScreen`**:
   - Users **cannot bypass** a mandatory update screen to access old screens.
   - Tapping **Download & Install Update** streams the signed `.apk` over HTTPS, triggers Android's package installer via a secure `FileProvider` (`MainActivity.kt`), or offers a browser download fallback.

---

## Step-by-Step: Releasing an Update to All Users

### 1. Bump the Version in `mobile/pubspec.yaml`
Increment BOTH the semantic version and the integer build number (`+N`):
```yaml
version: 1.1.0+2
```
*(In Android, `versionCode` is the integer after `+`, e.g., `2`. Every new release must have a strictly higher integer build code than the previous release.)*

### 2. Build the Optimized Release APKs
From `mobile/`:
```powershell
flutter pub get
flutter build apk --release --split-per-abi --split-debug-info=build/app/symbols
```
Output APK paths (with R8 shrinking, resource trimming, dedicated release keystore signing, and per-ABI splitting):
- `mobile/build/app/outputs/flutter-apk/app-arm64-v8a-release.apk` (Recommended for modern 64-bit Android phones)
- `mobile/build/app/outputs/flutter-apk/app-armeabi-v7a-release.apk` (Older 32-bit Android phones)

*(Tip: Keep `mobile/android/app/ff360-release.jks`, `mobile/android/key.properties`, and `mobile/build/app/symbols` backed up privately — they are gitignored for security, and keeping the same `.jks` signing key lets future updates install cleanly over older versions.)*

> **Production Signing Tip**: Before distributing widely to relatives outside your development machine, generate an upload/release keystore (`keytool -genkey -v ...`) and configure signing in `mobile/android/app/build.gradle.kts`. Keep the same signing key across all future releases so Android allows in-place upgrades over previously installed versions without uninstalling!

### 3. Host the APK & Publish the Release Record
Upload `app-release.apk` to an HTTPS URL (for example, GitHub Releases `releases/download/v1.1.0/family-finance-360-v1.1.0.apk`, Firebase Hosting, Cloudflare R2, etc.).

Then activate the update using either:
- **Option A (Web or Mobile Admin Console)**:
  Sign in as a Family Admin -> **Admin Console / Family & Admin** -> **Android App Releases & Forced Updates** -> enter `Version Code = 2`, `Version Name = 1.1.0`, `Min Supported Version Code = 2`, toggle **Mandatory**, paste the APK `https://...` URL, and click **Publish Release**.
- **Option B (PowerShell CLI Script)**:
  ```powershell
  .\mobile\scripts\publish_release.ps1 `
    -ApiBaseUrl "https://family-finance-360-backend.onrender.com/api/v1" `
    -AdminEmail "prabodh4138@gmail.com" `
    -DownloadUrl "https://github.com/prabodh4138/family-finance-360/releases/download/v1.1.0/app-release.apk" `
    -MinSupportedVersionCode 2 `
    -Mandatory `
    -ReleaseNotes "Security & performance improvements."
  ```

Immediately after publishing:
- Every user running `versionCode = 1` sees the **Update Required (v1.1.0)** screen on open, resume, or next API call and must install the new APK to continue.

---

## Local Development Tips

- **Default Backend**: Points to `https://family-finance-360-backend.onrender.com/api/v1`.
- **Testing Against Local PC Backend**: On the Sign-In screen or in **Family & Admin -> Server URL**, tap **Server Settings** and set `http://10.0.2.2:8000/api/v1` (Android Emulator) or `http://<YOUR_PC_LAN_IP>:8000/api/v1` (physical phone on same Wi-Fi).
- **Running Automated Checks**:
  ```powershell
  cd mobile
  flutter analyze
  flutter test
  ```
