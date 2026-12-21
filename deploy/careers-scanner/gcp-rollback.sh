#!/usr/bin/env bash
# Rollback of the Atlas Careers Scanner on Google Cloud, in increasing strength. Each level is safe to repeat.
#   bash gcp-rollback.sh pause      pause the Scheduler job (nothing runs any more; everything else stays)
#   bash gcp-rollback.sh block      also remove the trigger identity's permission to start a run
#   bash gcp-rollback.sh previous   send all traffic to the previous revision of the service
#   bash gcp-rollback.sh delete     remove jobs, service, images, repository, source bucket and the three service accounts
# Enabled APIs are left enabled (an enabled API costs nothing). No organization policy is touched.
. "$(dirname "$0")/lib.sh"; guard; L=(--location "$REGION"); MODE="${1:-}"
pause() { for j in "$JOB" "$JOB_QUALIFY"; do exists gcloud scheduler jobs describe "$j" "${P[@]}" "${L[@]}" && gcloud scheduler jobs pause "$j" "${P[@]}" "${L[@]}" >/dev/null && pass "paused $j"; done; return 0; }
case "$MODE" in
  pause) pause ;;
  block) pause; gcloud run services remove-iam-policy-binding "$SERVICE" "${P[@]}" --region "$REGION" --member "serviceAccount:$TRIGGER" --role roles/run.invoker --quiet >/dev/null && pass "the trigger identity can no longer start a run" ;;
  previous)
    PREV="$(gcloud run revisions list "${P[@]}" --region "$REGION" --service "$SERVICE" --sort-by='~metadata.creationTimestamp' --format='value(metadata.name)' --limit 2 | sed -n 2p)"
    [[ -n "$PREV" ]] || die "there is no previous revision"
    gcloud run services update-traffic "$SERVICE" "${P[@]}" --region "$REGION" --to-revisions "$PREV=100" --quiet && pass "traffic on $PREV" ;;
  delete)
    confirm "This DELETES the scanner's Google Cloud resources in $PROJECT_ID."
    for j in "$JOB" "$JOB_QUALIFY"; do exists gcloud scheduler jobs describe "$j" "${P[@]}" "${L[@]}" && gcloud scheduler jobs delete "$j" "${P[@]}" "${L[@]}" --quiet; done
    exists gcloud run services describe "$SERVICE" "${P[@]}" --region "$REGION" && gcloud run services delete "$SERVICE" "${P[@]}" --region "$REGION" --quiet
    exists gcloud artifacts repositories describe "$REPO" "${P[@]}" "${L[@]}" && gcloud artifacts repositories delete "$REPO" "${P[@]}" "${L[@]}" --quiet
    exists gcloud storage buckets describe "gs://$SOURCE_BUCKET" "${P[@]}" && gcloud storage rm --recursive "gs://$SOURCE_BUCKET" --quiet
    gcloud projects remove-iam-policy-binding "$PROJECT_ID" --member "serviceAccount:$BUILD" --role roles/logging.logWriter --condition None --quiet >/dev/null 2>&1 || true
    for sa in "$RUNTIME" "$TRIGGER" "$BUILD"; do exists gcloud iam service-accounts describe "$sa" "${P[@]}" && gcloud iam service-accounts delete "$sa" "${P[@]}" --quiet; done
    pass "removed. On the Supabase side run: .\\deploy\\careers-scanner\\supabase-deploy.ps1 -Rollback" ;;
  *) die "choose one of: pause | block | previous | delete" ;;
esac
