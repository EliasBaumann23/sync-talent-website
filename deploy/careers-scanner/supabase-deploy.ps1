# Deploys the three staged Edge Functions of this package to the Atlas Supabase project and sets the two identifiers of
# the scanner's Google identity. CHANGES THE HOSTED PROJECT: run only after the consolidated plan is approved.
#   .\deploy\careers-scanner\supabase-deploy.ps1 -Subject <numeric id> -Email careers-scanner-runtime@sync-talent-atlas-scanner.iam.gserviceaccount.com
#   .\deploy\careers-scanner\supabase-deploy.ps1 -Rollback      removes careers-scanner and its two settings
# Uses the Supabase CLI through npx.cmd with your existing sign-in. Handles no secret and prints none.
param([string]$Subject = '', [string]$Email = '', [switch]$Rollback)
$ErrorActionPreference = 'Stop'
$Ref = 'whshftshatlasonqjsxe'
$Functions = @('careers-apply', 'careers-housekeeping', 'careers-scanner')
function Run([string[]]$CliArgs) { & npx.cmd --yes supabase @CliArgs; if ($LASTEXITCODE -ne 0) { throw "supabase $($CliArgs[0..2] -join ' ') failed. Nothing further was changed." } }

if ($Rollback) {
  Run @('functions', 'delete', 'careers-scanner', '--project-ref', $Ref)
  Run @('secrets', 'unset', 'CAREERS_SCANNER_SUBJECT', 'CAREERS_SCANNER_EMAIL', '--project-ref', $Ref)
  Write-Host "Removed careers-scanner and its settings. No CV can be inspected or released any more (fail closed)."
  Write-Host "careers-apply and careers-housekeeping stay at this revision; version 1 can be redeployed from careers-edge-functions-stage-4.2a.zip."
  exit 0
}

if ($Subject -notmatch '^\d{6,30}$') { throw "-Subject must be the numeric unique ID printed by gcp-deploy.sh" }
if ($Email -ne 'careers-scanner-runtime@sync-talent-atlas-scanner.iam.gserviceaccount.com') { throw "-Email must be the scanner's runtime service account" }
$Package = Resolve-Path (Join-Path $PSScriptRoot '..\..')
$Source = Join-Path $Package 'staged-supabase\staged-functions'
foreach ($f in $Functions + '_shared') { if (-not (Test-Path (Join-Path $Source $f))) { throw "Not found in the package: $f" } }

# A clean working folder with exactly the reviewed source and the gateway setting each function needs.
$Work = Join-Path $env:TEMP ("atlas-supabase-" + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path (Join-Path $Work 'supabase\functions') | Out-Null
foreach ($f in $Functions + '_shared') { Copy-Item -Recurse (Join-Path $Source $f) (Join-Path $Work "supabase\functions\$f") }
$Config = "project_id = `"$Ref`"`n" + (($Functions | ForEach-Object { "[functions.$_]`nverify_jwt = false`n" }) -join '')
Set-Content -Path (Join-Path $Work 'supabase\config.toml') -Value $Config -Encoding ascii

Push-Location $Work
try {
  # careers-scanner first: without its two settings it answers every request like a missing function.
  foreach ($f in @('careers-scanner', 'careers-housekeeping', 'careers-apply')) { Run @('functions', 'deploy', $f, '--project-ref', $Ref, '--no-verify-jwt') }
  Run @('secrets', 'set', "CAREERS_SCANNER_SUBJECT=$Subject", "CAREERS_SCANNER_EMAIL=$Email", '--project-ref', $Ref)
  Run @('functions', 'list', '--project-ref', $Ref)
} finally { Pop-Location; Remove-Item -Recurse -Force $Work }
Write-Host "`nDeployed. Next: in Google Cloud Shell run  bash gcp-qualify.sh"
