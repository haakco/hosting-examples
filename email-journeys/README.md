# Email journeys

Create a two-version (A/B) onboarding journey with a wait, a condition, and a goal, start it,
report an idempotent contact event, read per-version results, and pause it again.

You need an active [sending package](https://hosting.haak.co/docs/send-application-mail), a direct
company member API token with email manage permission (impersonated sessions are refused), two
published campaign template revisions (see [`send-application-mail`](../send-application-mail/)),
`curl`, `jq`, and `python3` (unless you set `HOSTING_EVENT_UUID` yourself).

## Environment variables

| Variable | Required | Default | Purpose |
| --- | --- | --- | --- |
| `HOSTING_COMPANY` | Yes | — | Your Hosting company slug |
| `HOSTING_API_TOKEN` | Yes | — | Company member bearer token with `email.manage` permission |
| `HOSTING_TEMPLATE_REVISION_A` | Yes | — | Published 64-hex campaign template revision for version A |
| `HOSTING_TEMPLATE_REVISION_B` | Yes | — | Published 64-hex campaign template revision for version B and follow-up |
| `HOSTING_API_URL` | No | `https://hosting.haak.co/api/v1` | Hosting API base URL |
| `HOSTING_CONTACT_EMAIL` | No | `sam@example.test` | Contact address reported in the contact event |
| `HOSTING_EVENT_NAME` | No | `upgraded` | Event name matching the journey goal |
| `HOSTING_EVENT_KEY` | No | `onboarding-upgrade-1` | Stable business key hashed into a deterministic UUIDv5 |
| `HOSTING_EVENT_UUID` | No | Derived UUIDv5 | Explicit idempotency UUID for the contact event |

Never commit tokens or live customer addresses. Pass `HOSTING_API_TOKEN` from your secret store;
`run.sh` sends the `Authorization` header through a file descriptor so the token does not appear in
`curl`'s arguments.

## Run the full example

Run from this directory in Bash:

```bash
export HOSTING_COMPANY='your-company'
export HOSTING_API_TOKEN='your-company-member-token'
export HOSTING_TEMPLATE_REVISION_A='aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'
export HOSTING_TEMPLATE_REVISION_B='bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb'

./run.sh
```

## What each step does

### 1. Create the 2-version (A/B) journey

[`journey.json`](journey.json) defines five steps triggered on `signup` with goal `upgraded`:

1. `welcome` (`send`) — splits contacts 50/50 between `email` (version A) and `emailB` (version B).
2. `wait_one_day` (`wait`) — waits 24 hours after `welcome` is sent.
3. `check_activated` (`condition`) — checks whether the contact has recorded the `activated` event
   since entering; if not, jumps forward to `follow_up`.
4. `done` (`exit`) — ends the journey for contacts who already activated.
5. `follow_up` (`send`) — sends a follow-up to contacts who did not activate.

```bash
curl --fail-with-body --silent --show-error \
  --header @<(printf 'Authorization: Bearer %s\nContent-Type: application/json\n' "$HOSTING_API_TOKEN") \
  --data-binary @journey.json \
  "${HOSTING_API_URL}/c/${HOSTING_COMPANY}/email/journeys"
```

Journeys are created paused (`"running": false`). Expected response (`201 Created`):

```json
{
  "uuid": "019b1234-5678-7abc-8def-0123456789ab",
  "name": "Onboarding welcome",
  "version": 1,
  "running": false,
  "goal": "upgraded",
  "steps": [
    { "id": "welcome", "kind": "send" },
    { "id": "wait_one_day", "kind": "wait" },
    { "id": "check_activated", "kind": "condition" },
    { "id": "done", "kind": "exit" },
    { "id": "follow_up", "kind": "send" }
  ]
}
```

### 2. Start the journey

```bash
curl --fail-with-body --silent --show-error --request PUT \
  --header @<(printf 'Authorization: Bearer %s\nContent-Type: application/json\n' "$HOSTING_API_TOKEN") \
  --data-binary '{"running":true}' \
  "${HOSTING_API_URL}/c/${HOSTING_COMPANY}/email/journeys/${JOURNEY_ID}/running"
```

Expected response (`200 OK`):

```json
{
  "uuid": "019b1234-5678-7abc-8def-0123456789ab",
  "running": true,
  "startedAt": "2026-12-11T18:00:00Z"
}
```

### 3. Report an idempotent contact event

Derive `id` deterministically from your application's business event key (for example a UUIDv5) so
retries on network timeouts do not double-count the event:

```bash
EVENT_UUID=$(python3 -c 'import sys, uuid; print(uuid.uuid5(uuid.NAMESPACE_URL, sys.argv[1]))' \
  "https://hosting.haak.co/examples/email-journeys/${HOSTING_COMPANY}/sam@example.test/upgraded/onboarding-upgrade-1")

jq -n --arg id "$EVENT_UUID" --arg occurredAt "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
  '{id: $id, email: "sam@example.test", name: "upgraded", occurredAt: $occurredAt}' |
  curl --fail-with-body --silent --show-error \
    --header @<(printf 'Authorization: Bearer %s\nContent-Type: application/json\n' "$HOSTING_API_TOKEN") \
    --data-binary @- \
    "${HOSTING_API_URL}/c/${HOSTING_COMPANY}/email/journeys/contact-events"
```

Expected response (`200 OK`):

```json
{
  "recorded": true
}
```

### 4. Read journey results

```bash
curl --fail-with-body --silent --show-error \
  --header @<(printf 'Authorization: Bearer %s\n' "$HOSTING_API_TOKEN") \
  "${HOSTING_API_URL}/c/${HOSTING_COMPANY}/email/journeys" |
  jq --arg id "$JOURNEY_ID" '.journeys[] | select(.uuid == $id) | {uuid, name, version, running, contacts, emails}'
```

Expected output:

```json
{
  "uuid": "019b1234-5678-7abc-8def-0123456789ab",
  "name": "Onboarding welcome",
  "version": 1,
  "running": true,
  "contacts": {
    "active": 2,
    "completed": 1,
    "goal": 1,
    "withdrawn": 0,
    "failed": 0
  },
  "emails": [
    { "stepId": "welcome", "version": "a", "sent": 4, "goals": 1, "linkQuery": "utm_source=journey" },
    { "stepId": "welcome", "version": "b", "sent": 4, "goals": 2, "linkQuery": "utm_source=journey" }
  ]
}
```

### 5. Pause the journey

```bash
curl --fail-with-body --silent --show-error --request PUT \
  --header @<(printf 'Authorization: Bearer %s\nContent-Type: application/json\n' "$HOSTING_API_TOKEN") \
  --data-binary '{"running":false}' \
  "${HOSTING_API_URL}/c/${HOSTING_COMPANY}/email/journeys/${JOURNEY_ID}/running"
```

Expected response (`200 OK`):

```json
{
  "uuid": "019b1234-5678-7abc-8def-0123456789ab",
  "running": false
}
```
