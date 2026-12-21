# Shared helpers. Sourced, never run.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; . "$HERE/config.env"
SA_DOMAIN="$PROJECT_ID.iam.gserviceaccount.com"
RUNTIME="$SA_RUNTIME@$SA_DOMAIN"; TRIGGER="$SA_TRIGGER@$SA_DOMAIN"; BUILD="$SA_BUILD@$SA_DOMAIN"
P=(--project "$PROJECT_ID"); PASSED=0; FAILED=0
say()  { printf '\n== %s\n' "$*"; }
pass() { PASSED=$((PASSED+1)); printf 'PASS  %s\n' "$*"; }
fail() { FAILED=$((FAILED+1)); printf 'FAIL  %s\n' "$*"; }
note() { printf 'NOTE  %s\n' "$*"; }
die()  { printf '\nSTOPPED: %s\nNothing further was changed.\n' "$*" >&2; exit 1; }
# The signed-in account must belong to the organization, and the project must be the Atlas scanner project.
guard() {
  ACCOUNT="$(gcloud config get-value account 2>/dev/null)"
  [[ "$ACCOUNT" == *"@$ACCOUNT_DOMAIN" ]] || die "signed in as '${ACCOUNT:-nobody}', not an @$ACCOUNT_DOMAIN account"
  local number; number="$(gcloud projects describe "$PROJECT_ID" --format='value(projectNumber)' 2>/dev/null)"
  [[ "$number" == "$PROJECT_NUMBER" ]] || die "project $PROJECT_ID not found or its number is not $PROJECT_NUMBER"
}
confirm() {   # resource-changing scripts only
  printf '\n%s\nType the project ID (%s) to proceed: ' "$1" "$PROJECT_ID"; local answer; read -r answer
  [[ "$answer" == "$PROJECT_ID" ]] || die "not confirmed"
}
exists() { "$@" >/dev/null 2>&1; }
service_url() { gcloud run services describe "$SERVICE" "${P[@]}" --region "$REGION" --format='value(status.url)' 2>/dev/null; }
# No workload identity may ever have a key, and the service may never be public.
assert_keyless() {
  local sa keys
  for sa in "$RUNTIME" "$TRIGGER" "$BUILD"; do
    exists gcloud iam service-accounts describe "$sa" "${P[@]}" || continue
    keys="$(gcloud iam service-accounts keys list --iam-account "$sa" "${P[@]}" --managed-by=user --format='value(name)' 2>/dev/null | wc -l)"
    [[ "$keys" == "0" ]] || die "$sa has $keys user-managed key(s); none may exist"
  done
}
assert_private() {
  local policy; policy="$(gcloud run services get-iam-policy "$SERVICE" "${P[@]}" --region "$REGION" --format=json 2>/dev/null)" || return 0
  if grep -Eq 'allUsers|allAuthenticatedUsers' <<<"$policy"; then die "the service has a public binding"; fi
}
