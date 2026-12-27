$ErrorActionPreference = "Stop"

Write-Host "BASEBALL Android clean rebuild" -ForegroundColor Cyan

if (Test-Path ".\android\gradlew.bat") {
    Push-Location android
    try { .\gradlew.bat --stop | Out-Null } catch {}
    Pop-Location
}

Get-Process java,dart,flutter -ErrorAction SilentlyContinue |
    Stop-Process -Force -ErrorAction SilentlyContinue

foreach ($path in @(".\build", ".\.dart_tool", ".\android\.gradle")) {
    if (Test-Path $path) { Remove-Item $path -Recurse -Force }
}

flutter clean
flutter pub get
flutter doctor -v

Write-Host ""
Write-Host "Android dependency check:" -ForegroundColor Green
Push-Location android
.\gradlew.bat --version
Pop-Location

Write-Host ""
Write-Host "Run: flutter run" -ForegroundColor Green
