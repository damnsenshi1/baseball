param(
  [Parameter(Mandatory=$true)][string]$ApkPath,
  [string]$TemplatePath = "PUBLISH_V1_2_3_TEMPLATE.sql",
  [string]$OutputPath = "PUBLISH_V1_2_3_READY.sql"
)

$ErrorActionPreference = "Stop"
if (-not (Test-Path $ApkPath)) { throw "APK bulunamadı: $ApkPath" }
if (-not (Test-Path $TemplatePath)) { throw "SQL template bulunamadı: $TemplatePath" }

$sha = (Get-FileHash -Algorithm SHA256 $ApkPath).Hash.ToLowerInvariant()
$size = (Get-Item $ApkPath).Length
$sql = Get-Content $TemplatePath -Raw
$sql = $sql.Replace('__APK_SHA256__', $sha).Replace('__APK_SIZE_BYTES__', "$size")
Set-Content -Path $OutputPath -Value $sql -Encoding UTF8
Write-Host "Hazır: $OutputPath"
Write-Host "SHA-256: $sha"
Write-Host "Boyut: $size byte"
