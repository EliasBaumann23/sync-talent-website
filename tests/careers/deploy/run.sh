#!/usr/bin/env bash
# Tests supabase-deploy-package5.ps1 against a stand-in for "npx supabase" (standin-npx.py): the "project" is a folder,
# nothing is contacted. The stand-in stores, like the hosted platform, only the modules a function loads when it runs
# (modules reached only through "import type" are not stored; STANDIN_KEEP_TYPES=1 stores them too), and can be told
# to fail a download, return an empty or partial one, drop, change or add a deployed file, and fail delete, deploy or list.
# Needs PowerShell: nix shell nixpkgs#powershell. NOT VERIFIED by this test: the folder layout of a real download.
set -uo pipefail; T=${DEPLOY_TEST_DIR:-/tmp/ps1test}; REPO="$(cd "$(dirname "$0")/../../.." && pwd)"; mkdir -p $T/bin; cp "$REPO/tests/careers/deploy/standin-npx.py" $T/bin/npx.cmd; chmod +x $T/bin/npx.cmd
reset() { rm -rf $T/home $T/store $T/tmp $T/pkg $T/calls.log $T/secrets.json; mkdir -p $T/home $T/store $T/tmp $T/pkg/deploy/careers-applications $T/pkg/staged-supabase
  cp -r "$REPO/supabase/staged-functions" $T/pkg/staged-supabase/staged-functions; cp "$REPO/deploy/careers-applications/supabase-deploy-package5.ps1" $T/pkg/deploy/careers-applications/
  for f in careers-apply careers-housekeeping careers-scanner; do mkdir -p $T/store/$f/$f $T/store/$f/_shared/careers; printf "// EARLIER %s\nimport { x } from '../_shared/careers/old.ts';\n" $f > $T/store/$f/$f/index.ts; echo "export const x = 1; // EARLIER shared of $f" > $T/store/$f/_shared/careers/old.ts; done; }
PS() { ( cd $T/pkg && env PATH="$T/bin:$PATH" USERPROFILE=$T/home TEMP=$T/tmp STANDIN_STORE=$T/store "$@" nix shell nixpkgs#powershell -c pwsh -NoLogo -NoProfile -File deploy/careers-applications/supabase-deploy-package5.ps1 ${ARGS:-} > $T/out.txt 2>&1; echo $? ); }
N=0; BAD=0; t() { N=$((N+1)); local name="$1" want="$2" pattern="$3"; shift 3; local rc; rc=$("$@"); if [ "$rc" = "$want" ] && grep -qE "$pattern" $T/out.txt; then echo "PASS  $name"; else echo "FAIL  $name (exit $rc, wanted $want / $pattern)"; tail -n 6 $T/out.txt; BAD=$((BAD+1)); fi; }
V() { ARGS=-VerifyOnly PS "$@"; }; R() { ARGS=-Rollback PS "$@"; }
reset; t "deployment: four functions deployed, 53 loaded files verified in both directions" 0 "all 53 required files of 4 functions .*nothing else is deployed" PS env
t "the three type-only modules the platform does not store are named" 0 "not stored \(type-only\): careers-staff : _shared/careers/retention.ts" V env
N=$((N+1)); [ "$(grep -c 'not stored (type-only)' $T/out.txt)" = 3 ] && grep -q '0 deployed and identical, 3 not stored' $T/out.txt && echo "PASS  exactly maintenance.ts, reconcile.ts and retention.ts of careers-staff, nothing else" || { echo "FAIL  type-only list"; cat $T/out.txt | tail -8; BAD=$((BAD+1)); }
t "verify-only reports the rollback baseline without changing it" 0 "ROLLBACK BASELINE \(4 files, untouched\)  careers-scanner : 2 files it loads are all saved" V env
reset; t "a platform that stores type-only modules too: 53 loaded + 3 type-only identical" 0 "3 deployed and identical, 0 not stored" PS env STANDIN_KEEP_TYPES=1
reset; t "a stored type-only module that differs from the reviewed one" 1 "careers-staff : _shared/careers/retention.ts \(differs\)" PS env STANDIN_KEEP_TYPES=1 STANDIN_TAMPER_TYPE=careers-staff
reset; t "a module imported as a type in one place and loaded in another is missing" 1 "careers-staff : _shared/careers/backup.ts \(required, missing" PS env STANDIN_DROP=careers-staff:_shared/careers/backup.ts
reset; t "a module that is loaded (not type-only) cannot hide behind the type-only rule" 1 "careers-housekeeping : _shared/careers/maintenance.ts \(required, missing" PS env STANDIN_DROP=careers-housekeeping:_shared/careers/maintenance.ts
reset; PS env >/dev/null
t "verify-only passes on an unchanged deployment" 0 "SOURCE COMPARISON PASSED" V env
rm $T/store/careers-apply/_shared/careers/turnstile.ts; t "a shared module missing in the deployment" 1 "careers-apply : _shared/careers/turnstile.ts \(required, missing" V env
reset; t "a shared module that is only imported by another shared module is missing" 1 "careers-staff : _shared/careers/s3.ts \(required, missing" PS env STANDIN_DROP=careers-staff:_shared/careers/s3.ts
reset; t "an unexpected file in the deployment" 1 "not-reviewed.ts \(deployed, but not part" PS env STANDIN_EXTRA=careers-scanner
reset; t "a changed shared module" 1 "careers-housekeeping : _shared/careers/ports.ts \(differs\)" PS env STANDIN_TAMPER_SHARED=careers-housekeeping
reset; PS env >/dev/null
t "a partial download that reports success" 1 "careers-apply : _shared/careers/apply.ts \(required, missing" V env STANDIN_PARTIAL_DOWNLOAD=careers-apply
t "an empty download that reports success" 1 "careers-staff \(the download is empty\)" V env STANDIN_EMPTY_DOWNLOAD=careers-staff
t "a failed download" 1 "careers-scanner \(download failed\)" V env STANDIN_FAIL_DOWNLOAD=careers-scanner
reset; rm $T/pkg/staged-supabase/staged-functions/_shared/careers/s3.ts; t "an incomplete package is refused before anything is deployed" 1 "imports a file that does not exist" PS env; ! grep -q 'functions deploy' $T/calls.log 2>/dev/null || { echo "FAIL  something was deployed"; BAD=$((BAD+1)); }
reset; PS env >/dev/null
t "rollback: verified" 0 "Rolled back and verified" R env
reset; PS env >/dev/null
t "rollback: delete fails -> not reported as rolled back" 1 "careers-staff is STILL DEPLOYED" R env STANDIN_FAIL_DELETE=1
t "rollback: one redeploy fails -> reported, the others restored" 1 "careers-housekeeping was NOT redeployed" R env STANDIN_FAIL_DEPLOY=careers-housekeeping
t "rollback: a restored function differs from the saved one" 1 "careers-scanner : careers-scanner/index.ts \(differs\)" R env STANDIN_TAMPER=careers-scanner
t "rollback: the function list cannot be read -> removal not confirmed" 1 "is not confirmed" R env STANDIN_FAIL_LIST=1
t "rollback repeated: completes" 0 "Rolled back and verified" R env
reset; t "deployment interrupted at the third function" 1 "deploy careers-staff failed" PS env STANDIN_FAIL_DEPLOY=careers-staff
B1=$(cd $T/home && find . -type f | sort | xargs sha256sum | sha256sum); t "resumed: completes" 0 "Deployed and verified" PS env; B2=$(cd $T/home && find . -type f | sort | xargs sha256sum | sha256sum)
N=$((N+1)); [ "$B1" = "$B2" ] && echo "PASS  the saved backup is byte-identical after the resumed run" || { echo "FAIL  backup changed"; BAD=$((BAD+1)); }
reset; printf "import type { T } from '../_shared/careers/types-only.ts';\n" >> $T/store/careers-apply/careers-apply/index.ts; PS env >/dev/null
t "rollback from a baseline whose function has a type-only import the platform never stored" 0 "Rolled back and verified" R env
reset; t "rollback without a backup changes nothing" 1 "No complete backup" R env
echo; echo "$((N-BAD)) of $N passed"; exit $BAD
