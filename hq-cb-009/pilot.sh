#!/usr/bin/env bash
set -Eeuo pipefail

: "${CLOUDFLARE_API_TOKEN:?AIT environment secret is required}"
: "${CF_ACCOUNT_ID:?Cloudflare account ID is required}"
: "${PILOT_MODE:?Choose RUN_AIT_PILOT or RESTORE_BASELINE}"

readonly API="https://api.cloudflare.com/client/v4"
readonly WORKER="lioness-weekly-save-test"
readonly BASELINE_VERSION="e7329769-1dfc-4a15-a2f6-17c0caf42fed"
readonly BASELINE_DEPLOYMENT="3f3352ec-6a16-4a2e-bd4a-9cd42c8eccd5"
readonly D1_ID="f76466f5-dee6-4ac0-9baf-ef322c14736d"
readonly PILOT_MESSAGE="HQ-CB-009 harmless synthetic AIT pilot"
readonly DEPLOYMENTS="/accounts/${CF_ACCOUNT_ID}/workers/scripts/${WORKER}/deployments"
readonly SETTINGS="/accounts/${CF_ACCOUNT_ID}/workers/scripts/${WORKER}/settings"
readonly URL="https://${WORKER}.apps-d8e.workers.dev/__hq_cb_009_health"

candidate_version=""
deployment_attempted=0

request() {
  local method="$1" path="$2" body="${3-}"
  if [[ "$method" == "POST" ]]; then
    curl --fail --silent --show-error --max-time 30 \
      -X POST \
      -H "Authorization: Bearer ${CLOUDFLARE_API_TOKEN}" \
      -H "Content-Type: application/json" \
      --data "$body" "${API}${path}"
  else
    curl --fail --silent --show-error --max-time 30 \
      -H "Authorization: Bearer ${CLOUDFLARE_API_TOKEN}" \
      "${API}${path}"
  fi
}

active_is() {
  local response="$1" version="$2"
  jq -e --arg version "$version" '
    (.result.deployments[0].versions | length) == 1 and
    .result.deployments[0].versions[0].version_id == $version and
    .result.deployments[0].versions[0].percentage == 100
  ' <<<"$response" >/dev/null
}

baseline_is_exact() {
  local response="$1"
  jq -e --arg deployment "$BASELINE_DEPLOYMENT" --arg version "$BASELINE_VERSION" '
    .success == true and
    .result.deployments[0].id == $deployment and
    (.result.deployments[0].versions | length) == 1 and
    .result.deployments[0].versions[0].version_id == $version and
    .result.deployments[0].versions[0].percentage == 100
  ' <<<"$response" >/dev/null
}

active_is_pilot_candidate() {
  jq -e --arg message "$PILOT_MESSAGE" --arg baseline "$BASELINE_VERSION" '
    (.result.deployments[0].versions | length) == 1 and
    .result.deployments[0].versions[0].percentage == 100 and
    .result.deployments[0].versions[0].version_id != $baseline and
    .result.deployments[0].annotations["workers/message"] == $message
  ' <<<"$1" >/dev/null
}

post_deployment() {
  local version="$1" message="$2" body response deployment_id="" post_ok=0 current
  body="$(jq -nc --arg version "$version" --arg message "$message" '{
    strategy: "percentage",
    versions: [{version_id: $version, percentage: 100}],
    annotations: {"workers/message": $message}
  }')"
  if response="$(request POST "$DEPLOYMENTS" "$body" 2>/dev/null)"; then post_ok=1; fi
  if [[ "$post_ok" -eq 1 ]] && jq -e 'type == "object"' <<<"$response" >/dev/null 2>&1; then
    jq -c '{
      success_type:(.success|type), result_type:(.result|type),
      id_type:(.result.id|type), created_on_type:(.result.created_on|type),
      source_type:(.result.source|type), strategy_type:(.result.strategy|type),
      versions_type:(.result.versions|type)
    }' <<<"$response"
    deployment_id="$(jq -r 'if (.result.id|type)=="string" and (.result.id|test("^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$")) then .result.id else "" end' <<<"$response")"
  else
    echo "POST outcome is failed or ambiguous; checking authoritative AIT deployment state without repeating the POST."
  fi
  for attempt in 1 2 3 4 5; do
    current="$(request GET "$DEPLOYMENTS")" || return 1
    if [[ -n "$deployment_id" ]] && jq -e --arg id "$deployment_id" --arg version "$version" '
      .success == true and .result.deployments[0].id == $id and
      (.result.deployments[0].versions | length) == 1 and
      .result.deployments[0].versions[0].version_id == $version and
      .result.deployments[0].versions[0].percentage == 100
    ' <<<"$current" >/dev/null; then
      echo "Cloudflare GET confirms deployment ID serving requested version at 100%."
      return 0
    fi
    if [[ -z "$deployment_id" ]] && jq -e --arg version "$version" --arg message "$message" '
      .success == true and
      (.result.deployments[0].versions | length) == 1 and
      .result.deployments[0].versions[0].version_id == $version and
      .result.deployments[0].versions[0].percentage == 100 and
      .result.deployments[0].annotations["workers/message"] == $message
    ' <<<"$current" >/dev/null; then
      echo "Cloudflare GET confirms requested pilot deployment at 100% after ambiguous POST response."
      return 0
    fi
    if [[ "$attempt" -lt 5 ]]; then sleep "$attempt"; fi
  done
  echo "Cloudflare GET did not confirm requested version at 100%; no repeated POST was attempted."
  return 1
}

restore_baseline_if_pilot_active() {
  local current
  current="$(request GET "$DEPLOYMENTS")" || return 1
  if active_is "$current" "$BASELINE_VERSION"; then
    echo "AIT already serves the exact baseline version at 100%."
    return 0
  fi
  if ! active_is_pilot_candidate "$current"; then
    echo "Current AIT deployment is not the identified HQ-CB-009 pilot; no overwrite attempted."
    return 1
  fi
  echo "Restoring exact original AIT version ${BASELINE_VERSION}."
  post_deployment "$BASELINE_VERSION" "HQ-CB-009 exact AIT baseline restoration" || return 1
  current="$(request GET "$DEPLOYMENTS")" || return 1
  active_is "$current" "$BASELINE_VERSION" || return 1
  echo "AIT restoration to the exact baseline version is verified at 100%."
}

restore_on_exit() {
  local exit_code=$?
  trap - EXIT
  if [[ "$deployment_attempted" -eq 1 ]]; then
    if ! restore_baseline_if_pilot_active; then
      echo "Automatic restoration did not complete; use the manually triggered RESTORE_BASELINE mode."
      exit 1
    fi
  fi
  exit "$exit_code"
}

if [[ "${GITHUB_REF:-}" != "refs/heads/ait" ]]; then
  echo "This pilot can run only from the ait branch."
  exit 1
fi

case "$PILOT_MODE" in
  RESTORE_BASELINE)
    restore_baseline_if_pilot_active
    exit 0
    ;;
  RUN_AIT_PILOT)
    ;;
  *)
    echo "Unsupported mode."
    exit 1
    ;;
esac

trap restore_on_exit EXIT

if [[ ! -f hq-cb-009/worker.js ]]; then
  echo "Synthetic candidate module is missing."
  exit 1
fi

echo "Checking that AIT still serves the exact expected baseline."
before="$(request GET "$DEPLOYMENTS")"
baseline_is_exact "$before" || { echo "AIT baseline drift detected; stopping before mutation."; exit 1; }

echo "Checking AIT configuration without reading database contents or secret values."
settings="$(request GET "$SETTINGS")"
jq -e --arg d1 "$D1_ID" '
  (.result.bindings | map({
    name, type,
    id: (if .type == "d1" then (.database_id // .id) else null end)
  }) | sort_by(.name)) ==
  [
    {name:"GATES_INBOX", type:"d1", id:$d1},
    {name:"OPENAI_API_KEY", type:"secret_text", id:null},
    {name:"ROYAL_RECORDS_OWNER", type:"plain_text", id:null},
    {name:"ROYAL_RECORDS_SERVICE_ACCOUNT", type:"secret_text", id:null}
  ]
' <<<"$settings" >/dev/null

compatibility_date="$(jq -er '.result.compatibility_date' <<<"$settings")"
compatibility_flags="$(jq -c '.result.compatibility_flags // []' <<<"$settings")"
metadata="$(jq -nc --arg date "$compatibility_date" --argjson flags "$compatibility_flags" '{
  main_module:"worker.js",
  compatibility_date:$date,
  compatibility_flags:$flags,
  keep_bindings:["d1","plain_text","secret_text"],
  annotations:{"workers/message":"HQ-CB-009 harmless synthetic AIT pilot"}
}')"

echo "Uploading a self-contained synthetic version with existing bindings retained."
upload="$(
  curl --fail --silent --show-error --max-time 60 \
    -X POST \
    -H "Authorization: Bearer ${CLOUDFLARE_API_TOKEN}" \
    -F "metadata=$metadata;type=application/json" \
    -F "worker.js=@hq-cb-009/worker.js;type=application/javascript+module" \
    "${API}/accounts/${CF_ACCOUNT_ID}/workers/scripts/${WORKER}/versions"
)"
candidate_version="$(jq -er '.result.id' <<<"$upload")"
candidate_info="$(request GET "/accounts/${CF_ACCOUNT_ID}/workers/scripts/${WORKER}/versions/${candidate_version}")"
jq -e --arg version "$candidate_version" --arg d1 "$D1_ID" '
  .success == true and
  .result.id == $version and
  (
    [.result.resources.bindings[] | {
      name, type,
      id: (if .type == "d1" then (.database_id // .id) else null end)
    }] | sort_by(.name)
  ) ==
  [
    {name:"GATES_INBOX", type:"d1", id:$d1},
    {name:"OPENAI_API_KEY", type:"secret_text", id:null},
    {name:"ROYAL_RECORDS_OWNER", type:"plain_text", id:null},
    {name:"ROYAL_RECORDS_SERVICE_ACCOUNT", type:"secret_text", id:null}
  ]
' <<<"$candidate_info" >/dev/null

echo "Candidate version passed the binding-preservation check."
echo "Synthetic module SHA-256: $(sha256sum hq-cb-009/worker.js | cut -d ' ' -f 1)"

echo "Rechecking the exact AIT baseline immediately before deployment."
predeploy="$(request GET "$DEPLOYMENTS")"
baseline_is_exact "$predeploy" || { echo "AIT baseline drift detected immediately before mutation; stopping."; exit 1; }

deployment_attempted=1
post_deployment "$candidate_version" "$PILOT_MESSAGE"

echo "Candidate version is serving 100% on AIT; running a read-only synthetic health check."
smoke="$(curl --fail --silent --show-error --max-time 20 --retry 4 --retry-connrefused --retry-delay 2 "$URL")"
if [[ "$smoke" != "HQ-CB-009 synthetic smoke passed" ]]; then
  echo "Synthetic health check returned an unexpected response."
  exit 1
fi
echo "Synthetic health check passed."
echo "Restoration to the exact original AIT version will now run automatically."
