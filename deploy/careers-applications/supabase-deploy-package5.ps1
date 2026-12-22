# Deploys the four Edge Functions of Package 5 (careers-apply, careers-housekeeping, careers-scanner, careers-staff) to
# the Atlas Supabase project. CHANGES THE HOSTED PROJECT: run only after Elias authorized the Package 6 plan.
#   .\deploy\careers-applications\supabase-deploy-package5.ps1              deploy
#   .\deploy\careers-applications\supabase-deploy-package5.ps1 -Rollback    remove careers-staff and redeploy the three
#                                                                            functions saved before Package 5
# Before deploying it saves the functions deployed now to %USERPROFILE%\atlas-supabase-backup-before-package5 (taken once,
# never overwritten; the earlier backup atlas-supabase-backup-before-rev3 is not touched). It reads NO secret and sets
# exactly one setting, the PUBLIC Turnstile site key of the careers widget (it is sent to every browser that opens the
# form; the Turnstile secret, the hostname list and every other setting are left exactly as they are). After the
# deployment it downloads the four functions again and compares them with the reviewed package in both directions:
# every file a function loads when it runs (its folder and every module it imports, directly or indirectly) must be
# deployed and identical, and nothing else may be deployed. A failed, empty or partial download fails the comparison.
# Modules reached ONLY through "import type" / "export type ... from" hold no code the function runs: the platform
# erases those statements when it builds the function and does not store such a module (found in Package 6:
# careers-staff, runtime.ts -> "import type { MaintenanceDeps } from './maintenance.ts'"). Such a module may therefore be
# absent; if it IS deployed it must still be identical to the reviewed one. Every absent one is listed by name.
# -VerifyOnly runs that comparison alone. -Rollback reports success only after it has confirmed that careers-staff is
# gone and that the three restored functions equal the saved ones. Every changing command carries --yes.
# Safe to run again after a failure.
param([switch]$Rollback, [switch]$VerifyOnly)
$ErrorActionPreference = 'Stop'
$Ref = 'whshftshatlasonqjsxe'
$Functions = @('careers-scanner', 'careers-housekeeping', 'careers-staff', 'careers-apply')   # deployment order
$Earlier = @('careers-apply', 'careers-housekeeping', 'careers-scanner')
$SiteKey = '0x4AAAAAAG2tq1nDwaUu-rMR'   # public value (Cloudflare Turnstile site key of the careers widget)
function Run([string[]]$CliArgs) { & npx.cmd --yes supabase @CliArgs | Out-Host; if ($LASTEXITCODE -ne 0) { throw "supabase $($CliArgs[0..2] -join ' ') failed. Nothing further was changed." } }
function Soft([string[]]$CliArgs) { & npx.cmd --yes supabase @CliArgs | Out-Host; return ($LASTEXITCODE -eq 0) }
function Config([string]$Dir, [string[]]$Names) {
  $c = "project_id = `"$Ref`"`n" + (($Names | ForEach-Object { "[functions.$_]`nverify_jwt = false`n" }) -join '')
  Set-Content -Path (Join-Path $Dir 'supabase\config.toml') -Value $c -Encoding ascii
}

# The files a function consists of: everything in its own folder plus every module reached from there through
# relative imports, followed to the end (a shared module that imports another shared module included).
#   -Types no       only what the function loads when it runs: "import type ..." / "export type ... from" statements are
#                   not followed. Only these exact statement forms count as type-only; every other import, a mixed
#                   "import { a, type B }" and a dynamic import() included, counts as loaded (the strict side).
#   -Types strict   type-only statements are followed too; a module that does not exist is an error (the package).
#   -Types lenient  as strict, but a module reached only through a type-only statement may be absent (a download).
$TypeOnly = '(?m)^[ \t]*(?:import|export)\s+type\s+(?:\{[^}]*\}|\*(?:\s+as\s+\w+)?|\w+)\s*from\s*[''"](\.{1,2}/[^''"]+)[''"]'
$AnyImport = '(?:\bfrom\s*|\bimport\s*\(?\s*)[''"](\.{1,2}/[^''"]+)[''"]'
function Get-Required([string]$Root, [string]$Name, [ValidateSet('no', 'strict', 'lenient')][string]$Types = 'no') {
  $seen = @{}; $queue = [System.Collections.Queue]::new()
  foreach ($file in @(Get-ChildItem -Recurse -File (Join-Path $Root $Name))) { $queue.Enqueue(@($file.FullName, $false)) }
  if ($queue.Count -eq 0 -or -not (Test-Path (Join-Path $Root "$Name\index.ts"))) { throw "$Name has no index.ts in $Root" }
  while ($queue.Count -gt 0) {
    $item = $queue.Dequeue(); $file = [System.IO.Path]::GetFullPath($item[0]); if ($seen.ContainsKey($file)) { continue }
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {
      if ($item[1] -and $Types -eq 'lenient') { continue }
      throw "$Name imports a file that does not exist: $file"
    }
    $seen[$file] = $true
    if ($file -notmatch '\.(ts|tsx|js|mjs)$') { continue }
    $text = Get-Content -Raw -LiteralPath $file
    foreach ($m in [regex]::Matches($text, $TypeOnly)) { if ($Types -ne 'no') { $queue.Enqueue(@((Join-Path (Split-Path $file) $m.Groups[1].Value), $true)) } }
    foreach ($m in [regex]::Matches([regex]::Replace($text, $TypeOnly, ''), $AnyImport)) { $queue.Enqueue(@((Join-Path (Split-Path $file) $m.Groups[1].Value), $item[1])) }
  }
  $base = [System.IO.Path]::GetFullPath($Root).TrimEnd('\', '/')
  return @($seen.Keys | ForEach-Object { $_.Substring($base.Length + 1).Replace('\', '/') } | Sort-Object)
}
function Same([string]$A, [string]$B) { return ((Get-Content -Raw -LiteralPath $A) -replace "`r", '') -ceq ((Get-Content -Raw -LiteralPath $B) -replace "`r", '') }

# Downloads each deployed function into its own empty folder and compares it with $Root in BOTH directions:
#   every file the function loads when it runs (its folder and every module it imports, directly or indirectly) must
#   be deployed and identical (line endings ignored); a module reached only through type-only imports may be absent
#   but must be identical when it is deployed; and the deployment must contain no other file.
# A failed, empty or partial download, a missing, changed or unexpected file: each one fails the verification.
# Returns the list of problems (empty = verified) and prints nothing a reader could mistake for success.
function Compare-Deployed([string]$Root, [string[]]$Names) {
  $Bad = @(); $script:Compared = 0; $script:TypeSame = 0; $script:TypeAbsent = @()
  foreach ($f in $Names) {
    $Required = @(Get-Required $Root $f); $TypesOnly = @(Get-Required $Root $f -Types lenient | Where-Object { $Required -cnotcontains $_ })
    $Check = Join-Path $env:TEMP ("atlas-supabase-verify-" + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path (Join-Path $Check 'supabase') | Out-Null
    Push-Location $Check
    try {
      if (-not (Soft @('functions', 'download', $f, '--project-ref', $Ref))) { $Bad += "$f (download failed)"; continue }
      $Down = Join-Path $Check 'supabase\functions'
      $Deployed = @(); if (Test-Path $Down) { $Deployed = @(Get-ChildItem -Recurse -File $Down | ForEach-Object { $_.FullName.Substring($Down.Length + 1).Replace('\', '/') }) }
      if ($Deployed.Count -eq 0) { $Bad += "$f (the download is empty)"; continue }
      foreach ($rel in $Required) {
        if ($Deployed -cnotcontains $rel) { $Bad += "$f : $rel (required, missing in the deployment)"; continue }
        if (-not (Same (Join-Path $Down $rel) (Join-Path $Root $rel))) { $Bad += "$f : $rel (differs)"; continue }
        $script:Compared += 1
      }
      foreach ($rel in $TypesOnly) {
        if ($Deployed -cnotcontains $rel) { $script:TypeAbsent += "$f : $rel"; continue }
        if (-not (Same (Join-Path $Down $rel) (Join-Path $Root $rel))) { $Bad += "$f : $rel (differs)"; continue }
        $script:TypeSame += 1
      }
      foreach ($rel in $Deployed) { if ($Required -cnotcontains $rel -and $TypesOnly -cnotcontains $rel) { $Bad += "$f : $rel (deployed, but not part of the reviewed function)" } }
    } finally { Pop-Location; Remove-Item -Recurse -Force $Check }
  }
  return @($Bad | Sort-Object -Unique)
}
function Assert-Deployed([string]$Root, [string[]]$Names, [string]$What) {
  $Bad = @(Compare-Deployed $Root $Names)
  $Expected = 0; foreach ($f in $Names) { $Expected += @(Get-Required $Root $f).Count }
  if ($Bad.Count -gt 0 -or $script:Compared -ne $Expected -or $Expected -eq 0) {
    Write-Host "`nSOURCE COMPARISON FAILED ($What):"; $Bad | ForEach-Object { Write-Host "  $_" }
    throw "The deployed functions are not $What ($script:Compared of $Expected required files verified)."
  }
  Write-Host "`nSOURCE COMPARISON PASSED: all $Expected required files of $($Names.Count) functions are deployed and equal $What; nothing else is deployed."
  Write-Host "Type-only modules (declarations only, erased when the function is built, never loaded): $($script:TypeSame) deployed and identical, $($script:TypeAbsent.Count) not stored by the platform."
  $script:TypeAbsent | Sort-Object | ForEach-Object { Write-Host "  not stored (type-only): $_" }
}
$Backup = Join-Path $env:USERPROFILE 'atlas-supabase-backup-before-package5'
$Marker = Join-Path $Backup 'BACKUP-COMPLETE.txt'

if ($Rollback) {
  if (-not (Test-Path $Marker)) { throw "No complete backup at $Backup. Nothing was changed. Redeploy revision 3.3 from its reviewed package instead." }
  $Saved = Join-Path $Backup 'supabase\functions'
  foreach ($f in $Earlier) { [void](Get-Required $Saved $f) }   # the backup itself must be complete before anything is touched
  $Problems = @()
  # 1. The staff endpoint did not exist before Package 5: removing it closes CV download and erasure (fail closed).
  [void](Soft @('functions', 'delete', 'careers-staff', '--project-ref', $Ref, '--yes'))
  # 2. The three earlier functions. One failure does not stop the others: as much as possible is restored, and the failure is reported.
  Push-Location $Backup
  try { foreach ($f in $Earlier) { if (-not (Soft @('functions', 'deploy', $f, '--project-ref', $Ref, '--no-verify-jwt', '--yes'))) { $Problems += "$f was NOT redeployed" } } } finally { Pop-Location }
  # 3. Proof, not assumption: careers-staff must be absent from the list, and each restored function must equal the backup.
  $List = (& npx.cmd --yes supabase functions list --project-ref $Ref 2>&1 | Out-String); $ListOk = ($LASTEXITCODE -eq 0); Write-Host $List
  if (-not $ListOk) { $Problems += 'the list of deployed functions could not be read, so the removal of careers-staff is not confirmed' }
  elseif ($List -match 'careers-staff') { $Problems += 'careers-staff is STILL DEPLOYED (the delete failed)' }
  $Problems += @(Compare-Deployed $Saved $Earlier)
  if ($Problems.Count -gt 0) {
    Write-Host "`nROLLBACK INCOMPLETE. Do not treat the project as rolled back:"; $Problems | Sort-Object -Unique | ForEach-Object { Write-Host "  $_" }
    throw "Rollback incomplete: $($Problems.Count) problem(s). Run the same command again; if it fails again, tell Lovable the lines above."
  }
  Write-Host "`nRolled back and verified: the three functions equal the versions saved before Package 5; careers-staff is removed. No setting was changed."
  Write-Host "Settings added for Package 5 (email, backup, verification site key) are simply unused by the earlier functions."
  exit 0
}

$Package = Resolve-Path (Join-Path $PSScriptRoot '..\..')
$Source = Join-Path $Package 'staged-supabase\staged-functions'
foreach ($f in $Functions + '_shared') { if (-not (Test-Path (Join-Path $Source $f))) { throw "Not found in the package: $f" } }
foreach ($f in $Functions) { [void](Get-Required $Source $f -Types strict) }   # the package must be complete (every imported module present, type-only ones included) before anything is deployed
if ($VerifyOnly) {
  Assert-Deployed $Source $Functions 'the reviewed package'
  # Read-only look at the rollback baseline (nothing in it is changed): can each saved function still be redeployed from it?
  if (Test-Path $Marker) {
    $Saved = Join-Path $Backup 'supabase\functions'; $n = (Get-ChildItem -Recurse -File $Saved).Count
    foreach ($f in $Earlier) {
      try { $r = @(Get-Required $Saved $f).Count; $line = "$f : $r files it loads are all saved" } catch { $line = "$f : INCOMPLETE - $($_.Exception.Message)" }
      try { [void](Get-Required $Saved $f -Types strict) } catch { $line += "; a type-only module is not in the backup ($($_.Exception.Message))" }
      Write-Host "ROLLBACK BASELINE ($n files, untouched)  $line"
    }
  } else { Write-Host "ROLLBACK BASELINE: no complete backup at $Backup" }
  exit 0
}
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
  # The public site key of the form's verification widget. Nothing else is set; the Turnstile secret and the hostname list stay as they are.
  Run @('secrets', 'set', "CAREERS_TURNSTILE_SITE_KEY=$SiteKey", '--project-ref', $Ref, '--yes')
  Run @('functions', 'list', '--project-ref', $Ref)
  Write-Host "`nSetting NAMES present in the project (values are never shown):"
  Run @('secrets', 'list', '--project-ref', $Ref)
} finally { Pop-Location; Remove-Item -Recurse -Force $Work }
Assert-Deployed $Source $Functions 'the reviewed package'
Write-Host "`nDeployed and verified. Tell Lovable: 'Package 5 functions deployed'. Lovable then runs backend-verify-package5.sh."
