#!/usr/bin/env bash
# Create, start, exercise, inspect, and pause an A/B email journey via Hosting's company-scoped API.
set -euo pipefail

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

: "${HOSTING_API_URL:=https://hosting.haak.co/api/v1}"
: "${HOSTING_COMPANY:?Set HOSTING_COMPANY to your Hosting company slug}"
: "${HOSTING_API_TOKEN:?Set HOSTING_API_TOKEN to a direct company member token with email.manage permission}"
: "${HOSTING_TEMPLATE_REVISION_A:?Set HOSTING_TEMPLATE_REVISION_A to a published 64-hex campaign template revision}"
: "${HOSTING_TEMPLATE_REVISION_B:?Set HOSTING_TEMPLATE_REVISION_B to a second published 64-hex campaign template revision}"
: "${HOSTING_CONTACT_EMAIL:=sam@example.test}"
: "${HOSTING_EVENT_NAME:=upgraded}"
: "${HOSTING_EVENT_KEY:=onboarding-upgrade-1}"

for cmd in curl jq; do
  command -v "$cmd" > /dev/null 2>&1 || {
    echo "Missing required command: $cmd" >&2
    exit 1
  }
done

for var in HOSTING_TEMPLATE_REVISION_A HOSTING_TEMPLATE_REVISION_B; do
  if [[ ! "${!var}" =~ ^[a-f0-9]{64}$ ]]; then
    echo "$var must be a 64-character lowercase hexadecimal template revision." >&2
    exit 1
  fi
done

if [ -z "${HOSTING_EVENT_UUID:-}" ]; then
  command -v python3 > /dev/null 2>&1 || {
    echo "Set HOSTING_EVENT_UUID or install python3 to derive a deterministic UUIDv5." >&2
    exit 1
  }
  HOSTING_EVENT_UUID=$(python3 -c 'import sys, uuid; print(uuid.uuid5(uuid.NAMESPACE_URL, sys.argv[1]))' \
    "https://hosting.haak.co/examples/email-journeys/${HOSTING_COMPANY}/${HOSTING_CONTACT_EMAIL}/${HOSTING_EVENT_NAME}/${HOSTING_EVENT_KEY}")
fi

base_url="${HOSTING_API_URL%/}/c/${HOSTING_COMPANY}/email/journeys"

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

echo "1. Creating 2-version (A/B) email journey with wait, condition, and goal..."
journey_payload=$(jq \
  --arg rev_a "$HOSTING_TEMPLATE_REVISION_A" \
  --arg rev_b "$HOSTING_TEMPLATE_REVISION_B" \
  '
  .definition.steps |= map(
    if .id == "welcome" then
      .email.revision = $rev_a | .emailB.revision = $rev_b
    elif .id == "follow_up" then
      .email.revision = $rev_b
    else
      .
    end
  )
  ' "$script_dir/journey.json")

created=$(api_json POST "$base_url" "$journey_payload")
journey_id=$(jq -er '.uuid' <<< "$created")
jq '{uuid, name, version, running, goal: .definition.goal, steps: [.definition.steps[] | {id, kind}]}' <<< "$created"

echo "2. Starting journey ${journey_id}..."
started=$(api_json PUT "${base_url}/${journey_id}/running" '{"running":true}')
jq '{uuid, running, startedAt}' <<< "$started"

echo "3. Reporting contact event '${HOSTING_EVENT_NAME}' with deterministic UUID ${HOSTING_EVENT_UUID}..."
occurred_at=$(date -u +%Y-%m-%dT%H:%M:%SZ)
event_payload=$(jq -n \
  --arg id "$HOSTING_EVENT_UUID" \
  --arg email "$HOSTING_CONTACT_EMAIL" \
  --arg name "$HOSTING_EVENT_NAME" \
  --arg occurredAt "$occurred_at" \
  '{id: $id, email: $email, name: $name, occurredAt: $occurredAt}')
receipt=$(api_json POST "${base_url}/contact-events" "$event_payload")
jq --arg id "$HOSTING_EVENT_UUID" '{id: $id, recorded}' <<< "$receipt"

echo "4. Reading journey results..."
listed=$(api_json GET "$base_url")
jq --arg id "$journey_id" \
  '.journeys[] | select(.uuid == $id) | {uuid, name, version, running, contacts, emails}' <<< "$listed"

echo "5. Pausing journey ${journey_id}..."
paused=$(api_json PUT "${base_url}/${journey_id}/running" '{"running":false}')
jq '{uuid, running}' <<< "$paused"
