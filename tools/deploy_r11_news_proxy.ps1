$ErrorActionPreference = 'Stop'
Write-Host 'BASEBALL R11 • Turkish News Proxy deploy' -ForegroundColor Cyan
npx supabase functions deploy news-proxy
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
Write-Host 'news-proxy deploy OK' -ForegroundColor Green
