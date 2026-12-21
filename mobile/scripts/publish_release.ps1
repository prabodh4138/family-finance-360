<#
.SYNOPSIS
Builds the Family Finance 360 Android APK (optional) and publishes an app release record
to the Family Finance 360 backend so existing users are prompted or required to upgrade.

.EXAMPLE
.\publish_release.ps1 `
  -ApiBaseUrl "https://family-finance-360-backend.onrender.com/api/v1" `
  -AdminEmail "admin@example.com" `
  -DownloadUrl "https://github.com/prabodh4138/family-finance-360/releases/download/v1.1.0/app-release.apk" `
  -MinSupportedVersionCode 2 `
  -Mandatory `
  -ReleaseNotes "Added new reports and mandatory security improvements." `
  -BuildApk
#>

param(
    [string]$ApiBaseUrl = "https://family-finance-360-backend.onrender.com/api/v1",
    [Parameter(Mandatory = $true)][string]$AdminEmail,
    [string]$AdminPassword,
    [Parameter(Mandatory = $true)][string]$DownloadUrl,
    [int]$MinSupportedVersionCode = 0,
    [switch]$Mandatory = $true,
    [string]$ReleaseNotes = "",
    [switch]$BuildApk
)

$ErrorActionPreference = "Stop"
$mobileRoot = Split-Path -Parent $PSScriptRoot
$pubspecPath = Join-Path $mobileRoot "pubspec.yaml"

if (-not (Test-Path $pubspecPath)) {
    throw "Could not find pubspec.yaml at $pubspecPath"
}

$versionLine = (Get-Content $pubspecPath | Where-Object { $_ -match '^version:\s*' } | Select-Object -First 1)
if (-not $versionLine -or $versionLine -notmatch '^version:\s*([0-9]+\.[0-9]+\.[0-9]+)\+([0-9]+)') {
    throw "pubspec.yaml must declare 'version: X.Y.Z+CODE' (found: $versionLine)"
}

$versionName = $Matches[1]
$versionCode = [int]$Matches[2]
if ($MinSupportedVersionCode -le 0) {
    $MinSupportedVersionCode = $versionCode
}

Write-Host "Detected mobile/pubspec.yaml version: $versionName (versionCode=$versionCode)" -ForegroundColor Cyan

if ($BuildApk) {
    Write-Host "Building release APK..." -ForegroundColor Cyan
    Push-Location $mobileRoot
    try {
        flutter pub get
        if ($LASTEXITCODE -ne 0) { throw "flutter pub get failed" }
        flutter build apk --release --split-per-abi --obfuscate --split-debug-info=build/app/symbols
        if ($LASTEXITCODE -ne 0) { throw "flutter build apk --release --split-per-abi failed" }
        $apkDir = Join-Path $mobileRoot "build\app\outputs\flutter-apk"
        Write-Host "Optimized split APKs built successfully in $apkDir :" -ForegroundColor Green
        Get-ChildItem $apkDir -Filter "*.apk" | ForEach-Object {
            Write-Host ("  - {0} ({1:N2} MB)" -f $_.Name, ($_.Length / 1MB)) -ForegroundColor Green
        }
        Write-Host "Upload app-arm64-v8a-release.apk (for modern 64-bit phones) to: $DownloadUrl" -ForegroundColor Yellow
    }
    finally {
        Pop-Location
    }
}

if (-not $AdminPassword) {
    $secPwd = Read-Host -Prompt "Enter Family Admin Password for $AdminEmail" -AsSecureString
    $ptr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($secPwd)
    try {
        $AdminPassword = [System.Runtime.InteropServices.Marshal]::PtrToStringAuto($ptr)
    }
    finally {
        [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr)
    }
}

$normalizedApi = $ApiBaseUrl.TrimEnd('/')
$loginBody = @{
    email    = $AdminEmail
    password = $AdminPassword
} | ConvertTo-Json

Write-Host "Authenticating admin account against $normalizedApi/auth/login..." -ForegroundColor Cyan
$loginResp = Invoke-RestMethod -Method Post -Uri "$normalizedApi/auth/login" -ContentType "application/json" -Body $loginBody
$token = $loginResp.access_token
if (-not $token) {
    throw "Authentication failed: access_token not returned."
}

$releasePayload = @{
    platform                   = "android"
    version_code               = $versionCode
    version_name               = $versionName
    min_supported_version_code = $MinSupportedVersionCode
    is_mandatory               = [bool]$Mandatory
    download_url               = $DownloadUrl
    release_notes              = $ReleaseNotes
} | ConvertTo-Json

$headers = @{
    Authorization = "Bearer $token"
}

Write-Host "Publishing Android release v$versionName ($versionCode)..." -ForegroundColor Cyan
$published = Invoke-RestMethod -Method Post -Uri "$normalizedApi/admin/app-releases" -Headers $headers -ContentType "application/json" -Body $releasePayload
Write-Host "Published release ID: $($published.id)" -ForegroundColor Green
Write-Host ($published | ConvertTo-Json -Depth 4)
