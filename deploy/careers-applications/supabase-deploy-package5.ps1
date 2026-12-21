# Deploys the four Edge Functions of Package 5 (careers-apply, careers-housekeeping, careers-scanner, careers-staff) to
# the Atlas Supabase project. CHANGES THE HOSTED PROJECT: run only after Elias authorized the Package 6 plan.
#   .\deploy\careers-applications\supabase-deploy-package5.ps1              deploy
#   .\deploy\careers-applications\supabase-deploy-package5.ps1 -Rollback    remove careers-staff and redeploy the three
#                                                                            functions saved before Package 5
# Before deploying it saves the functions deployed now to %USERPROFILE%\atlas-supabase-backup-before-package5 (taken once,
# never overwritten; the earlier backup atlas-supabase-backup-before-rev3 is not touched). It sets and reads NO secret:
# the optional settings are entered by Elias himself (README, section 2). Every changing command carries --yes.
# Safe to run again after a failure.
param([switch]$Rollback)
$ErrorActionPreference = 'Stop'
$Ref = 'whshftshatlasonqjsxe'
$Functions = @('careers-scanner', 'careers-housekeeping', 'careers-staff', 'careers-apply')   # deployment order
$Earlier = @('careers-apply', 'careers-housekeeping', 'careers-scanner')
function Run([string[]]$CliArgs) { & npx.cmd --yes supabase @CliArgs | Out-Host; if ($LASTEXITCODE -ne 0) { throw "supabase $($CliArgs[0..2] -join ' ') failed. Nothing further was changed." } }
function Soft([string[]]$CliArgs) { & npx.cmd --yes supabase @CliArgs | Out-Host; return ($LASTEXITCODE -eq 0) }
function Config([string]$Dir, [string[]]$Names) {
  $c = "project_id = `"$Ref`"`n" + (($Names | ForEach-Object { "[functions.$_]`nverify_jwt = false`n" }) -join '')
  Set-Content -Path (Join-Path $Dir 'supabase\config.toml') -Value $c -Encoding ascii
}
$Backup = Join-Path $env:USERPROFILE 'atlas-supabase-backup-before-package5'
$Marker = Join-Path $Backup 'BACKUP-COMPLETE.txt'

if ($Rollback) {
  if (-not (Test-Path $Marker)) { throw "No complete backup at $Backup. Nothing was changed. Redeploy revision 3.3 from its reviewed package instead." }
  # The staff endpoint did not exist before Package 5: removing it closes CV download and erasure (fail closed).
  if (-not (Soft @('functions', 'delete', 'careers-staff', '--project-ref', $Ref, '--yes'))) { Write-Host "NOTE: careers-staff was not deleted (already absent?)." }
  Push-Location $Backup
  try { foreach ($f in @('careers-scanner', 'careers-housekeeping', 'careers-apply')) { Run @('functions', 'deploy', $f, '--project-ref', $Ref, '--no-verify-jwt', '--yes') }; Run @('functions', 'list', '--project-ref', $Ref) } finally { Pop-Location }
  Write-Host "`nRolled back: the three functions are the versions saved before Package 5; careers-staff is removed. No setting was changed."
  Write-Host "Settings added for Package 5 (email, backup, verification site key) are simply unused by the earlier functions."
  exit 0
}

$Package = Resolve-Path (Join-Path $PSScriptRoot '..\..')
$Source = Join-Path $Package 'staged-supabase\staged-functions'
foreach ($f in $Functions + '_shared') { if (-not (Test-Path (Join-Path $Source $f))) { throw "Not found in the package: $f" } }
$Work = Join-Path $env:TEMP ("atlas-supabase-" + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path (Join-Path $Work 'supabase\functions') | Out-Null
foreach ($f in $Functions + '_shared') { Copy-Item -Recurse (Join-Path $Source $f) (Join-Path $Work "supabase\functions\$f") }
Config $Work $Functions

if (Test-Path $Marker) { Write-Host "Backup of the earlier functions already exists: $Backup (kept, not touched)" } else {
  if (Test-Path $Backup) { throw "$Backup exists but has no BACKUP-COMPLETE.txt. It is left untouched. Rename it yourself, then run again. Nothing was deployed." }
  $Stage = "$Backup.incomplete"
  if (Test-Path $Stage) { Remove-Item -Recurse -Force $Stage }
  New-Item -ItemType Directory -Path (Join-Path $Stage 'supabase') | Out-Null
  Push-Location $Stage
  try {
    foreach ($f in $Earlier) {
      Run @('functions', 'download', $f, '--project-ref', $Ref)
      if (-not (Test-Path (Join-Path $Stage "supabase\functions\$f\index.ts"))) { throw "The download of $f did not produce supabase\functions\$f\index.ts. Nothing was deployed." }
    }
    Config $Stage $Earlier
    $n = (Get-ChildItem -Recurse -File (Join-Path $Stage 'supabase\functions')).Count
    Set-Content -Path (Join-Path $Stage 'BACKUP-COMPLETE.txt') -Value "Taken $(Get-Date -Format o) before Package 5. Files: $n" -Encoding ascii
  } finally { Pop-Location }
  Move-Item $Stage $Backup
  Write-Host "Saved the currently deployed functions ($n files) to $Backup"
}

Push-Location $Work
try {
  foreach ($f in $Functions) { Write-Host "--- deploying $f"; Run @('functions', 'deploy', $f, '--project-ref', $Ref, '--no-verify-jwt', '--yes') }
  Run @('functions', 'list', '--project-ref', $Ref)
  Write-Host "`nSetting NAMES present in the project (values are never shown):"
  Run @('secrets', 'list', '--project-ref', $Ref)
} finally { Pop-Location; Remove-Item -Recurse -Force $Work }
Write-Host "`nDeployed. Tell Lovable: 'Package 5 functions deployed'. Lovable then runs backend-verify-package5.sh."
