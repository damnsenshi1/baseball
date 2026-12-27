$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root
New-Item -ItemType Directory -Force -Path '.\final_logs' | Out-Null

function Run-Step([string]$Name, [scriptblock]$Command) {
  Write-Host "`n=== $Name ===" -ForegroundColor Cyan
  & $Command
  $code = $LASTEXITCODE
  if ($null -eq $code) { $code = 0 }
  if ($code -eq 0) {
    Write-Host "PASS: $Name" -ForegroundColor Green
  } else {
    Write-Host "FAIL/WARN: $Name (exit=$code)" -ForegroundColor Yellow
  }
  return $code
}

$results = [ordered]@{}
$results['flutter doctor'] = Run-Step 'flutter doctor -v' { flutter doctor -v 2>&1 | Tee-Object -FilePath '.\final_logs\flutter_doctor.txt' }
$results['pub get'] = Run-Step 'flutter pub get' { flutter pub get 2>&1 | Tee-Object -FilePath '.\final_logs\pub_get.txt' }
$results['analyze'] = Run-Step 'flutter analyze' { flutter analyze 2>&1 | Tee-Object -FilePath '.\final_logs\flutter_analyze.txt' }
$results['test'] = Run-Step 'flutter test' { flutter test 2>&1 | Tee-Object -FilePath '.\final_logs\flutter_test.txt' }
$results['web build'] = Run-Step 'flutter build web --release' { flutter build web --release 2>&1 | Tee-Object -FilePath '.\final_logs\build_web.txt' }
$results['android build'] = Run-Step 'flutter build apk --debug' { flutter build apk --debug 2>&1 | Tee-Object -FilePath '.\final_logs\build_android.txt' }

Write-Host "`n=== FINAL SUMMARY ===" -ForegroundColor Cyan
$results.GetEnumerator() | ForEach-Object {
  $status = if ($_.Value -eq 0) { 'PASS' } else { "EXIT $($_.Value)" }
  Write-Host ("{0,-22} {1}" -f $_.Key, $status)
}
Write-Host "Logs: $root\final_logs" -ForegroundColor Cyan

if ($results['web build'] -ne 0 -or $results['android build'] -ne 0) { exit 1 }
exit 0
