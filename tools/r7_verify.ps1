$ErrorActionPreference = 'Continue'
if ($PSVersionTable.PSVersion.Major -ge 7) { $PSNativeCommandUseErrorActionPreference = $false }
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root
New-Item -ItemType Directory -Force -Path '.\r7_logs' | Out-Null

function Run-Step([string]$Name, [scriptblock]$Command) {
  Write-Host "`n=== $Name ===" -ForegroundColor Cyan
  & $Command
  $code = $LASTEXITCODE
  if ($null -eq $code) { $code = 0 }
  if ($code -eq 0) { Write-Host "PASS: $Name" -ForegroundColor Green }
  else { Write-Host "FAIL: $Name (exit=$code)" -ForegroundColor Red }
  return $code
}

$required = @(
  '.\lib\firebase_options.dart',
  '.\lib\core\push\fcm_push_service.dart',
  '.\android\app\google-services.json',
  '.\supabase\FCM_PUSH_BACKEND_R7.sql',
  '.\supabase\functions\fcm-push\index.ts'
)
$missing = $required | Where-Object { -not (Test-Path $_) }
if ($missing.Count -gt 0) {
  Write-Host "Eksik Firebase dosyalari:" -ForegroundColor Red
  $missing | ForEach-Object { Write-Host " - $_" }
  exit 2
}

$results = [ordered]@{}
$results['clean'] = Run-Step 'flutter clean' { flutter clean 2>&1 | Tee-Object -FilePath '.\r7_logs\clean.txt' }
$results['pub get'] = Run-Step 'flutter pub get' { flutter pub get 2>&1 | Tee-Object -FilePath '.\r7_logs\pub_get.txt' }
$results['strict analyze'] = Run-Step 'flutter analyze --fatal-infos --fatal-warnings' { flutter analyze --fatal-infos --fatal-warnings 2>&1 | Tee-Object -FilePath '.\r7_logs\flutter_analyze.txt' }
$results['tests'] = Run-Step 'flutter test' { flutter test 2>&1 | Tee-Object -FilePath '.\r7_logs\flutter_test.txt' }
$results['web release'] = Run-Step 'flutter build web --release --no-wasm-dry-run' { flutter build web --release --no-wasm-dry-run 2>&1 | Tee-Object -FilePath '.\r7_logs\build_web.txt' }
$results['android debug'] = Run-Step 'flutter build apk --debug' { flutter build apk --debug 2>&1 | Tee-Object -FilePath '.\r7_logs\build_android_debug.txt' }

Write-Host "`n=== R7 SUMMARY ===" -ForegroundColor Cyan
$bad = $false
$results.GetEnumerator() | ForEach-Object {
  $status = if ($_.Value -eq 0) { 'PASS' } else { "EXIT $($_.Value)" }
  if ($_.Value -ne 0) { $bad = $true }
  Write-Host ("{0,-24} {1}" -f $_.Key, $status)
}
Write-Host "Logs: $root\r7_logs" -ForegroundColor Cyan
if ($bad) { exit 1 }
exit 0
