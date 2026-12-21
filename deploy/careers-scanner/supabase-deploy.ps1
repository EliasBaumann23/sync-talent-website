# Deploys the three staged Edge Functions of this package to the Atlas Supabase project and sets the two identifiers of
# the scanner's Google identity. CHANGES THE HOSTED PROJECT: run only after the consolidated plan is approved.
#   .\deploy\careers-scanner\supabase-deploy.ps1 -Subject <numeric id> -Email careers-scanner-runtime@sync-talent-atlas-scanner.iam.gserviceaccount.com
#   .\deploy\careers-scanner\supabase-deploy.ps1 -Rollback      removes careers-scanner and its two settings and redeploys the
#                                                                 functions saved before this revision
# Before deploying it downloads the currently deployed functions to %USERPROFILE%\atlas-supabase-backup-before-rev3.
# Uses the Supabase CLI through npx.cmd with your existing sign-in. Handles no secret and prints none.
param([string]$Subject = '', [string]$Email = '', [switch]$Rollback)
$ErrorActionPreference = 'Stop'
$Ref = 'whshftshatlasonqjsxe'
$Functions = @('careers-apply', 'careers-housekeeping', 'careers-scanner')
function Run([string[]]$CliArgs) { & npx.cmd --yes supabase @CliArgs | Out-Host; if ($LASTEXITCODE -ne 0) { throw "supabase $($CliArgs[0..2] -join ' ') failed. Nothing further was changed." } }
function Soft([string[]]$CliArgs) { & npx.cmd --yes supabase @CliArgs | Out-Host; return ($LASTEXITCODE -eq 0) }
function Config([string]$Dir, [string[]]$Names) {
  $c = "project_id = `"$Ref`"`n" + (($Names | ForEach-Object { "[functions.$_]`nverify_jwt = false`n" }) -join '')
  Set-Content -Path (Join-Path $Dir 'supabase\config.toml') -Value $c -Encoding ascii
}
# The copy of what was deployed BEFORE this revision. Taken once, never overwritten: it is what -Rollback puts back.
$Backup = Join-Path $env:USERPROFILE 'atlas-supabase-backup-before-rev3'
$Marker = Join-Path $Backup 'BACKUP-COMPLETE.txt'

if ($Rollback) {
  # First close inspection and release (fail closed), then put the earlier functions back.
  if (-not (Soft @('secrets', 'unset', 'CAREERS_SCANNER_SUBJECT', 'CAREERS_SCANNER_EMAIL', '--project-ref', $Ref))) { Write-Host "NOTE: the two scanner settings were not removed (already absent?). Check with: npx supabase secrets list --project-ref $Ref" }
  $HadScanner = (Test-Path $Marker) -and ((Get-Content $Marker -Raw) -match 'careers-scanner=present')
  if (-not $HadScanner) { if (-not (Soft @('functions', 'delete', 'careers-scanner', '--project-ref', $Ref))) { Write-Host "NOTE: careers-scanner was not deleted (already absent?)." } }
  if (-not (Test-Path $Marker)) {
    Write-Host "No backup found at $Backup. careers-scanner and its settings are removed; no CV can be inspected or released (fail closed)."
    Write-Host "careers-apply and careers-housekeeping were NOT changed. Redeploy the earlier revision from its reviewed package if required."
    exit 1
  }
  Push-Location $Backup
  try { foreach ($f in @('careers-housekeeping', 'careers-apply')) { Run @('functions', 'deploy', $f, '--project-ref', $Ref, '--no-verify-jwt') }; Run @('functions', 'list', '--project-ref', $Ref) } finally { Pop-Location }
  Write-Host "`nRolled back: careers-apply and careers-housekeeping are the versions saved before this revision; the scanner endpoint and its two settings are removed."
  Write-Host "The five CAREERS secrets set in Stage 4.2A were never changed. Google Cloud resources are separate: bash gcp-rollback.sh delete"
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
Config $Work $Functions

# Before anything is changed: save the functions that are deployed now, so that -Rollback can restore them.
if (Test-Path $Marker) { Write-Host "Backup of the earlier functions already exists: $Backup (kept)" } else {
  if (Test-Path $Backup) { Remove-Item -Recurse -Force $Backup }
  New-Item -ItemType Directory -Path (Join-Path $Backup 'supabase') | Out-Null
  Push-Location $Backup
  try {
    foreach ($f in @('careers-apply', 'careers-housekeeping')) {
      Run @('functions', 'download', $f, '--project-ref', $Ref)
      if (-not (Test-Path (Join-Path $Backup "supabase\functions\$f\index.ts"))) { throw "The download of $f did not produce supabase\functions\$f\index.ts. Nothing was deployed." }
    }
    $Scanner = if (Soft @('functions', 'download', 'careers-scanner', '--project-ref', $Ref)) { 'present' } else { 'absent' }
    Config $Backup @('careers-apply', 'careers-housekeeping')
    $n = (Get-ChildItem -Recurse -File (Join-Path $Backup 'supabase\functions')).Count
    Set-Content -Path $Marker -Value "Taken $(Get-Date -Format o) before Stage 4.2B revision 3. careers-scanner=$Scanner. Files: $n" -Encoding ascii
    Write-Host "Saved the currently deployed functions ($n files) to $Backup"
  } finally { Pop-Location }
}

Push-Location $Work
try {
  # careers-scanner first: without its two settings it answers every request like a missing function.
  foreach ($f in @('careers-scanner', 'careers-housekeeping', 'careers-apply')) { Run @('functions', 'deploy', $f, '--project-ref', $Ref, '--no-verify-jwt') }
  Run @('secrets', 'set', "CAREERS_SCANNER_SUBJECT=$Subject", "CAREERS_SCANNER_EMAIL=$Email", '--project-ref', $Ref)
  Run @('functions', 'list', '--project-ref', $Ref)
} finally { Pop-Location; Remove-Item -Recurse -Force $Work }
Write-Host "`nDeployed. Next: in Google Cloud Shell run  bash gcp-qualify.sh"
