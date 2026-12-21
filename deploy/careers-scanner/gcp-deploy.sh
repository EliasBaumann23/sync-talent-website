#!/usr/bin/env bash
# Deploys the Atlas Careers Scanner. CHANGES RESOURCES. Repeatable: every step first checks what exists.
# Run from the unpacked package in Google Cloud Shell, only after the consolidated plan is approved:
#   bash gcp-deploy.sh
# Creates: 4 APIs enabled, 3 keyless service accounts, 1 image repository, 1 source bucket, 1 image, 1 private Cloud Run
# service (qualification mode), 1 invoker binding, 1 PAUSED Scheduler job. Creates no key and no public access.
. "$(dirname "$0")/lib.sh"; set -e; guard
PKG="$(cd "$HERE/../.." && pwd)"; SRC="$PKG/scanner"
[[ -f "$SRC/Dockerfile" && -f "$SRC/cloudbuild.yaml" && -f "$PKG/MANIFEST.sha256" ]] || die "run this from the unpacked package (scanner/ and MANIFEST.sha256 not found beside deploy/)"
(cd "$PKG" && sha256sum -c MANIFEST.sha256 --quiet) || die "the package does not match its manifest"
[[ "$(gcloud billing projects describe "$PROJECT_ID" --format='value(billingEnabled)')" == "True" ]] || die "billing is not enabled on the project"
confirm "This creates the scanner's Google Cloud resources in $PROJECT_ID ($REGION)."

say "1/8 APIs"
gcloud services enable run.googleapis.com artifactregistry.googleapis.com cloudbuild.googleapis.com cloudscheduler.googleapis.com "${P[@]}"

say "2/8 Service accounts (no keys, ever)"
make_sa() { exists gcloud iam service-accounts describe "$1@$SA_DOMAIN" "${P[@]}" || gcloud iam service-accounts create "$1" "${P[@]}" --display-name "$2"; }
make_sa "$SA_RUNTIME" "Careers scanner: runs the container (no roles)"
make_sa "$SA_TRIGGER" "Careers scanner: may start a run"
make_sa "$SA_BUILD"   "Careers scanner: builds the image"
for i in 1 2 3 4 5 6; do exists gcloud iam service-accounts describe "$BUILD" "${P[@]}" && break; sleep 5; done
assert_keyless

say "3/8 Image repository and build identity permissions"
exists gcloud artifacts repositories describe "$REPO" "${P[@]}" --location "$REGION" || gcloud artifacts repositories create "$REPO" "${P[@]}" --location "$REGION" --repository-format docker --description "Atlas Careers Scanner images"
gcloud artifacts repositories add-iam-policy-binding "$REPO" "${P[@]}" --location "$REGION" --member "serviceAccount:$BUILD" --role roles/artifactregistry.writer --quiet >/dev/null
gcloud projects add-iam-policy-binding "$PROJECT_ID" --member "serviceAccount:$BUILD" --role roles/logging.logWriter --condition None --quiet >/dev/null
exists gcloud storage buckets describe "gs://$SOURCE_BUCKET" "${P[@]}" || gcloud storage buckets create "gs://$SOURCE_BUCKET" "${P[@]}" --location "$REGION" --uniform-bucket-level-access --public-access-prevention
gcloud storage buckets add-iam-policy-binding "gs://$SOURCE_BUCKET" --member "serviceAccount:$BUILD" --role roles/storage.objectViewer --quiet >/dev/null

say "4/8 Image build (about 5 to 10 minutes; skipped when this exact package was already built)"
TAG="rev-$(sha256sum "$PKG/MANIFEST.sha256" | cut -c1-12)"; IMAGE="$REGION-docker.pkg.dev/$PROJECT_ID/$REPO/$SERVICE:$TAG"
if exists gcloud artifacts docker images describe "$IMAGE" "${P[@]}"; then note "image $TAG already exists"; else
  gcloud builds submit "$SRC" "${P[@]}" --config "$SRC/cloudbuild.yaml" --substitutions "_IMAGE=$IMAGE" \
    --service-account "projects/$PROJECT_ID/serviceAccounts/$BUILD" --gcs-source-staging-dir "gs://$SOURCE_BUCKET/source"
fi

say "5/8 Private Cloud Run service (qualification mode: a synthetic self-check is available to the trigger identity only)"
gcloud run deploy "$SERVICE" "${P[@]}" --region "$REGION" --image "$IMAGE" --service-account "$RUNTIME" \
  --no-allow-unauthenticated --invoker-iam-check --ingress all --cpu 1 --memory 2Gi --concurrency 1 --min-instances 0 --max-instances 1 \
  --timeout 600 --cpu-boost --cpu-throttling --execution-environment gen2 \
  --set-env-vars "SCANNER_BACKEND_URL=$BACKEND_URL,SCANNER_QUALIFY=1" --quiet
assert_private

say "6/8 The one identity allowed to start a run"
gcloud run services add-iam-policy-binding "$SERVICE" "${P[@]}" --region "$REGION" --member "serviceAccount:$TRIGGER" --role roles/run.invoker --quiet >/dev/null
assert_private; assert_keyless
URL="$(service_url)"; [[ "$URL" == https://*.run.app ]] || die "service address not available"

say "7/8 Scheduler job, created with a parked schedule, paused, then given its real schedule (it stays paused)"
if ! exists gcloud scheduler jobs describe "$JOB" "${P[@]}" --location "$REGION"; then
  gcloud scheduler jobs create http "$JOB" "${P[@]}" --location "$REGION" --schedule "$PARKED_SCHEDULE" --time-zone "Etc/UTC" --uri "$URL/v1/run" --http-method POST \
    --oidc-service-account-email "$TRIGGER" --oidc-token-audience "$URL" --attempt-deadline 630s --max-retry-attempts 0 --description "Atlas Careers Scanner: starts a pull run"
fi
gcloud scheduler jobs pause "$JOB" "${P[@]}" --location "$REGION" >/dev/null
gcloud scheduler jobs update http "$JOB" "${P[@]}" --location "$REGION" --schedule "$SCHEDULE" >/dev/null
STATE="$(gcloud scheduler jobs describe "$JOB" "${P[@]}" --location "$REGION" --format='value(state)')"
[[ "$STATE" == "PAUSED" ]] || { gcloud scheduler jobs pause "$JOB" "${P[@]}" --location "$REGION" >/dev/null; die "the Scheduler job was not paused (state $STATE); it has been paused again, check it"; }

say "8/8 Values for the Supabase step (identifiers, not secrets)"
SUBJECT="$(gcloud iam service-accounts describe "$RUNTIME" "${P[@]}" --format='value(uniqueId)')"
mkdir -p "$HERE/out"; printf 'CAREERS_SCANNER_SUBJECT=%s\nCAREERS_SCANNER_EMAIL=%s\n' "$SUBJECT" "$RUNTIME" > "$HERE/out/supabase-settings.txt"
printf '\nDEPLOYED. Service: %s (private). Scheduler job: PAUSED.\n\nNext, in Windows PowerShell, from the unpacked package:\n  .\\deploy\\careers-scanner\\supabase-deploy.ps1 -Subject %s -Email %s\nThen back here:  bash gcp-qualify.sh\n' "$URL" "$SUBJECT" "$RUNTIME"
