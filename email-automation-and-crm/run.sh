#!/usr/bin/env bash
# Exercise Release 6 & 7 email automation controls through Hosting's company-scoped API:
# address checks, inbound reply domains, tracking/archive settings and metrics,
# lead scoring rules/scores, and revocable CRM sync connectors.
set -euo pipefail

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

: "${HOSTING_API_URL:=https://hosting.haak.co/api/v1}"
: "${HOSTING_COMPANY:?Set HOSTING_COMPANY to your Hosting company slug}"
: "${HOSTING_API_TOKEN:?Set HOSTING_API_TOKEN to a direct company member token with email.manage permission}"
: "${HOSTING_INBOUND_DOMAIN:=replies.example.test}"
: "${HOSTING_CONTACT_EMAIL:=sam@example.test}"
: "${HOSTING_CRM_SYNC_KEY:=crm-sync-sam-example-1}"

for cmd in curl jq; do
  command -v "$cmd" > /dev/null 2>&1 || {
    echo "Missing required command: $cmd" >&2
    exit 1
  }
done

base_url="${HOSTING_API_URL%/}/c/${HOSTING_COMPANY}/email"

api_json() {
  local method=$1
  local url=$2
  local body=${3:-}

  if [ -n "$body" ]; then
    curl --fail-with-body --silent --show-error --request "$method" \
      --header @<(printf 'Authorization: Bearer %s\nAccept: application/json\nContent-Type: application/json\n' "$HOSTING_API_TOKEN") \
      --data-binary "$body" "$url"
  else
    curl --fail-with-body --silent --show-error --request "$method" \
      --header @<(printf 'Authorization: Bearer %s\nAccept: application/json\n' "$HOSTING_API_TOKEN") \
      "$url"
  fi
}

echo "1. Checking email addresses (handling valid, invalid, and unknown)..."
checks=$(api_json POST "${base_url}/address-checks" "$(cat "$script_dir/address-checks.json")")
while IFS= read -r item; do
  input=$(jq -r '.input' <<< "$item")
  normalized=$(jq -r '.normalizedEmail // empty' <<< "$item")
  status=$(jq -r '.status' <<< "$item")
  reason=$(jq -r '.reason' <<< "$item")
  is_role=$(jq -r '.isRole' <<< "$item")
  case "$status" in
    valid)
      echo "  [valid]   ${normalized:-$input} (reason=${reason}, role=${is_role}) -> keep / allow enrolment"
      ;;
    invalid)
      echo "  [invalid] ${input} (reason=${reason}) -> reject or suppress"
      ;;
    unknown)
      echo "  [unknown] ${normalized:-$input} (reason=${reason}) -> transient DNS failure; do not suppress, retry later"
      ;;
    *)
      echo "  [unexpected:${status}] ${input} (reason=${reason})" >&2
      exit 1
      ;;
  esac
done < <(jq -c '.results[]' <<< "$checks")

echo "2. Registering and verifying inbound reply domain..."
if [ -n "${HOSTING_INBOUND_DOMAIN_ID:-}" ]; then
  domain_id="$HOSTING_INBOUND_DOMAIN_ID"
  echo "  Reusing existing inbound domain ${domain_id}"
else
  inbound_payload=$(jq -n --arg domain "$HOSTING_INBOUND_DOMAIN" \
    '{domain: $domain, emitContactEvent: true, deliverWebhook: false, retentionDays: 30}')
  created_domain=$(api_json POST "${base_url}/inbound-domains" "$inbound_payload")
  domain_id=$(jq -er '.uuid' <<< "$created_domain")
  jq '{uuid, domain, verificationHost, verificationToken, verifiedAt, retentionDays}' <<< "$created_domain"
  echo "  Publish a DNS TXT record at $(jq -er '.verificationHost' <<< "$created_domain") with value $(jq -er '.verificationToken' <<< "$created_domain") before verification."
fi

verified_domain=$(api_json POST "${base_url}/inbound-domains/${domain_id}/verify")
jq '{uuid, domain, verifiedAt}' <<< "$verified_domain"

echo "3. Updating tracking and opt-in archive settings, then reading human vs automated metrics..."
tracking_payload=$(cat "$script_dir/tracking-settings.json")
if [ "${HOSTING_TRACKING_BASE_URL+set}" = "set" ]; then
  tracking_payload=$(jq --arg url "$HOSTING_TRACKING_BASE_URL" '.brandedBaseUrl = $url' <<< "$tracking_payload")
fi
updated_tracking=$(api_json PUT "${base_url}/tracking-settings" "$tracking_payload")
jq '{trackingEnabled, openTrackingEnabled, clickTrackingEnabled, brandedBaseUrl, archiveEnabled, archiveRetentionDays}' <<< "$updated_tracking"

if [ -n "${HOSTING_JOURNEY_ID:-}" ]; then
  metrics=$(curl --fail-with-body --silent --show-error --get \
    --header @<(printf 'Authorization: Bearer %s\nAccept: application/json\n' "$HOSTING_API_TOKEN") \
    --data-urlencode "journeyId=${HOSTING_JOURNEY_ID}" \
    "${base_url}/tracking-metrics")
else
  metrics=$(curl --fail-with-body --silent --show-error --get \
    --header @<(printf 'Authorization: Bearer %s\nAccept: application/json\n' "$HOSTING_API_TOKEN") \
    "${base_url}/tracking-metrics")
fi
jq '{
  human: {opens: .counts.humanOpens, clicks: .counts.humanClicks},
  automated: {opens: .counts.automatedOpens, clicks: .counts.automatedClicks},
  byStep: (.byStep // [])
}' <<< "$metrics"

echo "4. Creating a lead-scoring rule and reading contact scores..."
created_rule=$(api_json POST "${base_url}/lead-scoring/rules" "$(cat "$script_dir/lead-score-rule.json")")
jq '{uuid, name, triggerKind, eventName, points, maxPerContact}' <<< "$created_rule"

scores=$(curl --fail-with-body --silent --show-error --get \
  --header @<(printf 'Authorization: Bearer %s\nAccept: application/json\n' "$HOSTING_API_TOKEN") \
  --data-urlencode "email=${HOSTING_CONTACT_EMAIL}" \
  --data-urlencode "limit=10" \
  "${base_url}/lead-scoring/scores")
jq '{scores}' <<< "$scores"

echo "5. Creating a CRM sync connector, queueing an idempotent sync, and revoking the connector..."
connector_payload=$(cat "$script_dir/crm-connector.json")
if [ -n "${HOSTING_CRM_ENDPOINT_URL:-}" ]; then
  connector_payload=$(jq --arg url "$HOSTING_CRM_ENDPOINT_URL" '.endpointUrl = $url' <<< "$connector_payload")
fi
if [ -n "${HOSTING_CRM_CREDENTIAL:-}" ]; then
  connector_payload=$(jq --arg cred "$HOSTING_CRM_CREDENTIAL" '. + {credential: $cred}' <<< "$connector_payload")
fi
created_connector=$(api_json POST "${base_url}/crm-connectors" "$connector_payload")
connector_id=$(jq -er '.uuid' <<< "$created_connector")
jq '{uuid, name, endpointUrl, authHeaderName, hasCredential, enabled, revokedAt}' <<< "$created_connector"

sync_payload=$(jq -n \
  --arg email "$HOSTING_CONTACT_EMAIL" \
  --arg key "$HOSTING_CRM_SYNC_KEY" \
  '{email: $email, idempotencyKey: $key}')
sync_delivery=$(api_json POST "${base_url}/crm-connectors/${connector_id}/sync" "$sync_payload")
jq '{uuid, connectorId, idempotencyKey, email, state, attemptCount}' <<< "$sync_delivery"

revoked_connector=$(api_json POST "${base_url}/crm-connectors/${connector_id}/revoke")
jq '{uuid, enabled, revokedAt}' <<< "$revoked_connector"
