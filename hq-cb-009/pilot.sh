#!/usr/bin/env bash
set -Eeuo pipefail

: "\${CLOUDFLARE_API_TOKEN:?AIT environment secret is required}"
: "\${CF_ACCOUNT_ID:?Cloudflare account ID is required}"

readonly API="https://api.cloudflare.com/client/v4"
readonly WORKER="lioness-weekly-save-test"
readonly BASELINE_VERSION="e7329769-1dfc-4a15-a2f6-17c0caf42fed"
readonly BASELINE_DEPLOYMENT="ad0559fe-f300-44b2-9540-fc145b00f204"
readonly D1_ID="f76466f5-dee6-4ac0-9baf-ef322c14736d"
readonly DEPLOYMENTS="/accounts/\${CF_ACCOUNT_ID}/workers/scripts/\${WORKER}/deployments"
readonly SETTINGS="/accounts/\${CF_ACCOUNT_ID}/workers/scripts/\${WORKER}/settings"
readonly URL="https://\${WORKER}.apps-d8e.workers.dev/__hq_cb_009_health"

candidate_version=""
deployment_attempted=0

request() {
  local method="$1" path="$2" body="\${3-}"
  if [[ "$method" == "POST" ]]; then
    curl --fail --silent --show-error --max-time 30 \\
      -X POST \\
      -H "Authorization: Bearer \${CLOUDFLARE_API_TOKEN}" \\
      -H "Content-Type: application/json" \\
      --data "$body" "\${API}\${path}"
  else
    curl --fail --silent --show-error --max-time 30 \\
      -H "Authorization: Bearer \${CLOUDFLARE_API_TOKEN}" \\
      "\${API}\${path}"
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

make_deployment_body() {
  local version="$1"
  jq -nc --arg version "$version" \
    --arg id "$(python3 -c 'import uuid; print(uuid.uuid4())')" \
    --arg created_on "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    '{
      id: $id,
      created_on: $created_on,
      source: "api",
      strategy: "percentage",
      versions: [{version_id: $version, percentage: 100}],
      annotations: {"workers/message": "HQ-CB-009 synthetic AIT pilot"}
    }'
}

restore_on_exit() {
  local exit_code=$?
  trap - EXIT
  if [[ "$deployment_attempted" -eq 1 ]]; then
    local current=""
    if ! current="$(request GET "$DEPLOYMENTS")"; then
      echo "Could not read AIT deployment during rollback; manual restoration is required."
      exit 1
    fi

    if active_is "$current" "$BASELINE_VERSION"; then
      echo "AIT is restored to the exact baseline version at 100%."
    elif [[ -n "$candidate_version" ]] && active_is "$current" "$candidate_version"; then
      echo "Restoring the exact original AIT version."
      local body restored
      body="$(make_deployment_body "$BASELINE_VERSION")"
      if ! request POST "$DEPLOYMENTS" "$body" >/dev/null; then
        echo "Rollback request failed; manual restoration is required."
        exit 1
      fi
      if ! restored="$(request GET "$DEPLOYMENTS")" || ! active_is "$restored" "$BASELINE_VERSION"; then
        echo "Rollback verification failed; manual restoration is required."
        exit 1
      fi
      echo "AIT rollback to the exact baseline version is verified at 100%."
    else
      echo "AIT is serving an unexpected version; no automatic overwrite was attempted."
      exit 1
    fi
  fi
  exit "$exit_code"
}
trap restore_on_exit EXIT

if [[ "\${GITHUB_REF:-}" != "refs/heads/ait" ]]; then
  echo "This pilot can run only from the ait branch."
  exit 1
fi

if [[ ! -f hq-cb-009/worker.js ]]; then
  echo "Synthetic candidate module is missing."
  exit 1
fi

echo "Checking that AIT still serves the exact expected baseline."
before="$(request GET "$DEPLOYMENTS")"
jq -e --arg deployment "$BASELINE_DEPLOYMENT" --arg version "$BASELINE_VERSION" '
  .success == true and
  .result.deployments[0].id == $deployment and
  (.result.deployments[0].versions | length) == 1 and
  .result.deployments[0].versions[0].version_id == $version and
  .result.deployments[0].versions[0].percentage == 100
' <<<"$before" >/dev/null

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
    -H "Authorization: Bearer \${CLOUDFLARE_API_TOKEN}" \
    -F "metadata=$metadata;type=application/json" \
    -F "worker.js=@hq-cb-009/worker.js;type=application/javascript+module" \
    "\${API}/accounts/\${CF_ACCOUNT_ID}/workers/scripts/\${WORKER}/versions"
)"
candidate_version="$(jq -er '.result.id' <<<"$upload")"
candidate_info="$(request GET "/accounts/\${CF_ACCOUNT_ID}/workers/scripts/\${WORKER}/versions/\${candidate_version}")"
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
jq -e --arg deployment "$BASELINE_DEPLOYMENT" --arg version "$BASELINE_VERSION" '
  .result.deployments[0].id == $deployment and
  (.result.deployments[0].versions | length) == 1 and
  .result.deployments[0].versions[0].version_id == $version and
  .result.deployments[0].versions[0].percentage == 100
' <<<"$predeploy" >/dev/null

deployment_attempted=1
candidate_body="$(make_deployment_body "$candidate_version")"
candidate_deployment="$(request POST "$DEPLOYMENTS" "$candidate_body")"
candidate_deployment_id="$(jq -er '.result.id' <<<"$candidate_deployment")"
during="$(request GET "$DEPLOYMENTS")"
active_is "$during" "$candidate_version"

echo "Candidate version is serving 100% on AIT; running a read-only synthetic health check."
smoke="$(curl --fail --silent --show-error --max-time 20 --retry 4 --retry-connrefused --retry-delay 2 "$URL")"
if [[ "$smoke" != "HQ-CB-009 synthetic smoke passed" ]]; then
  echo "Synthetic health check returned an unexpected response."
  exit 1
fi
echo "Synthetic health check passed."
echo "Restoration to the exact original AIT version will now run automatically."
