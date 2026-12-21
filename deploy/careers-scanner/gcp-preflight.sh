#!/usr/bin/env bash
# READ-ONLY preflight for the Atlas Careers Scanner. Changes nothing, enables nothing, prints no credential.
#   bash gcp-preflight.sh
. "$(dirname "$0")/lib.sh"; guard
read -r -d '' BUDGET_REPORT <<'PY' || true
import json, sys
budgets = json.load(sys.stdin); number = sys.argv[1]
if not budgets: print('FAIL  no budget exists on the billing account')
for b in budgets:
    f = b.get('budgetFilter', {}); a = b.get('amount', {}).get('specifiedAmount', {}); projects = f.get('projects') or []
    scope = 'ALL projects (covers this one, and future ones)' if not projects else ('includes this project' if f'projects/{number}' in projects else 'DOES NOT include this project')
    rules = ', '.join(f"{round(r.get('thresholdPercent', 0) * 100)}% {r.get('spendBasis', 'CURRENT_SPEND')}" for r in b.get('thresholdRules', []))
    print(f"NOTE  budget '{b.get('displayName')}': {a.get('units', '?')} {a.get('currencyCode', '?')} per {f.get('calendarPeriod', 'custom period')}; scope: {scope}; services: {'all' if not f.get('services') else len(f['services'])}; credits: {f.get('creditTypesTreatment', '?')}; alerts: {rules}")
print('NOTE  a budget only sends alerts; it does not stop spending')
PY
say "Account and project"
pass "signed in as an @$ACCOUNT_DOMAIN account; project $PROJECT_ID ($PROJECT_NUMBER)"
PARENT="$(gcloud projects describe "$PROJECT_ID" --format='value(parent.type,parent.id)' 2>/dev/null)"
[[ "$PARENT" == organization* ]] && pass "project belongs to an organization ($PARENT)" || fail "project parent is '$PARENT', expected an organization"

say "Billing and the financial guardrail"
BILLING="$(gcloud billing projects describe "$PROJECT_ID" --format='value(billingEnabled,billingAccountName)' 2>/dev/null)"
if [[ "$BILLING" == True* ]]; then pass "billing account linked"; else fail "no active billing account linked ($BILLING)"; fi
BA="${BILLING##*billingAccounts/}"
if [[ -n "$BA" && "$BA" != "$BILLING" ]]; then
  INFO="$(gcloud billing accounts describe "$BA" --format='value(open,currencyCode)' 2>/dev/null)" && note "billing account open / currency: ${INFO:-not readable}"
  if BUDGETS="$(gcloud billing budgets list --billing-account="$BA" --format=json 2>/dev/null)"; then
    python3 -c "$BUDGET_REPORT" "$PROJECT_NUMBER" <<<"$BUDGETS" || true
  else note "budgets not readable from here (Billing Budgets API not enabled for this project, or no permission). Nothing was enabled; check Billing > Budgets & alerts once."; fi
fi

say "Permissions of the signed-in account on the project"
NEED=(serviceusage.services.enable iam.serviceAccounts.create iam.serviceAccounts.actAs resourcemanager.projects.setIamPolicy artifactregistry.repositories.create cloudbuild.builds.create run.services.create run.services.setIamPolicy cloudscheduler.jobs.create storage.buckets.create logging.logEntries.list)
BODY="$(printf '"%s",' "${NEED[@]}")"
HAVE="$(curl -s -m 30 -X POST -H "Authorization: Bearer $(gcloud auth print-access-token 2>/dev/null)" -H 'Content-Type: application/json' \
  "https://cloudresourcemanager.googleapis.com/v1/projects/$PROJECT_ID:testIamPermissions" -d "{\"permissions\":[${BODY%,}]}" 2>/dev/null)"
for perm in "${NEED[@]}"; do grep -q "\"$perm\"" <<<"$HAVE" && pass "$perm" || fail "missing permission: $perm"; done

say "APIs (nothing is enabled here)"
ENABLED="$(gcloud services list --enabled "${P[@]}" --format='value(config.name)' 2>/dev/null)"
for api in run.googleapis.com artifactregistry.googleapis.com cloudbuild.googleapis.com cloudscheduler.googleapis.com; do
  grep -qx "$api" <<<"$ENABLED" && note "$api already enabled" || note "$api not enabled yet (the deployment enables it)"
done

say "Existing resources (a first deployment expects none)"
for sa in "$RUNTIME" "$TRIGGER" "$BUILD"; do exists gcloud iam service-accounts describe "$sa" "${P[@]}" && note "exists: $sa" || note "absent: $sa"; done
assert_keyless && pass "no workload identity has a user-managed key"
if grep -qx run.googleapis.com <<<"$ENABLED"; then URL="$(service_url)"; [[ -n "$URL" ]] && note "service exists: $URL" || note "service absent"; assert_private && pass "no public binding on the service"; fi

say "Organization policies (read-only; none is changed by any script)"
for c in iam.disableServiceAccountKeyCreation iam.disableServiceAccountKeyUpload iam.allowedPolicyMemberDomains iam.automaticIamGrantsForDefaultServiceAccounts; do
  V="$(gcloud resource-manager org-policies describe "$c" "${P[@]}" --effective --format='value(booleanPolicy.enforced,listPolicy.allowedValues)' 2>/dev/null)" && note "$c: ${V:-inherited default}" || note "$c: not readable from here"
done

printf '\n%s passed, %s failed. Nothing was changed.\n' "$PASSED" "$FAILED"; [[ "$FAILED" == 0 ]]
