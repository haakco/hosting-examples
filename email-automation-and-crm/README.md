# Email automation and CRM sync

Check email addresses before enrolment, register and verify an inbound reply domain, configure
open/click tracking and opt-in message archiving, read human versus automated engagement metrics,
score leads from contact events, and sync contacts through a revocable CRM connector.

You need an active [sending package](https://hosting.haak.co/docs/send-application-mail), a direct
company member API token with email manage permission (impersonated sessions are refused), `curl`,
and `jq`.

## Environment variables

| Variable | Required | Default | Purpose |
| --- | --- | --- | --- |
| `HOSTING_COMPANY` | Yes | — | Your Hosting company slug |
| `HOSTING_API_TOKEN` | Yes | — | Company member bearer token with `email.manage` permission |
| `HOSTING_API_URL` | No | `https://hosting.haak.co/api/v1` | Hosting API base URL |
| `HOSTING_INBOUND_DOMAIN` | No | `replies.example.test` | Inbound reply domain to register and verify |
| `HOSTING_INBOUND_DOMAIN_ID` | No | — | Existing inbound domain UUID to verify without re-registering |
| `HOSTING_TRACKING_BASE_URL` | No | From `tracking-settings.json` | Branded HTTPS tracking origin (set to `""` to use the default host) |
| `HOSTING_JOURNEY_ID` | No | — | Optional journey UUID filter for `tracking-metrics` |
| `HOSTING_CONTACT_EMAIL` | No | `sam@example.test` | Contact address used for score lookup and CRM sync |
| `HOSTING_CRM_ENDPOINT_URL` | No | From `crm-connector.json` | HTTPS endpoint URL for the CRM sync webhook |
| `HOSTING_CRM_CREDENTIAL` | No | — | Optional CRM auth header value, injected from env and never stored in files |
| `HOSTING_CRM_SYNC_KEY` | No | `crm-sync-sam-example-1` | Deterministic idempotency key for the CRM sync request |

Never commit tokens, credentials, or live customer data. `run.sh` passes `Authorization` via a file
descriptor so `HOSTING_API_TOKEN` never appears in `curl`'s arguments, and `crm-connector.json`
contains no credential.

## Run the full example

Run from this directory in Bash:

```bash
export HOSTING_COMPANY='your-company'
export HOSTING_API_TOKEN='your-company-member-token'
export HOSTING_INBOUND_DOMAIN='replies.your-domain.example'
export HOSTING_CRM_ENDPOINT_URL='https://crm.your-domain.example/webhook'
export HOSTING_CRM_CREDENTIAL='Bearer your-crm-webhook-token'

./run.sh
```

On a brand-new inbound domain, publish the returned DNS TXT record first and then re-run with
`HOSTING_INBOUND_DOMAIN_ID` set to the returned UUID so verification checks DNS without creating a
duplicate domain record.

## What each step does

### 1. Check email addresses (`valid`, `invalid`, and `unknown`)

Checks up to 50 addresses per request using syntax and DNS mail-route checks:

```bash
curl --fail-with-body --silent --show-error \
  --header @<(printf 'Authorization: Bearer %s\nContent-Type: application/json\n' "$HOSTING_API_TOKEN") \
  --data-binary @address-checks.json \
  "${HOSTING_API_URL}/c/${HOSTING_COMPANY}/email/address-checks"
```

Expected response (`200 OK`):

```json
{
  "results": [
    {
      "input": "sam@example.com",
      "normalizedEmail": "sam@example.com",
      "status": "valid",
      "reason": "mx_found",
      "isRole": false,
      "checkedAt": "2026-12-11T19:00:00Z"
    },
    {
      "input": "not-an-email",
      "status": "invalid",
      "reason": "syntax",
      "isRole": false,
      "checkedAt": "2026-12-11T19:00:00Z"
    },
    {
      "input": "person@example.test",
      "normalizedEmail": "person@example.test",
      "status": "unknown",
      "reason": "dns_lookup_unavailable",
      "isRole": false,
      "checkedAt": "2026-12-11T19:00:00Z"
    }
  ]
}
```

Handle all three verdicts explicitly:

- `valid` — safe to enrol; check `isRole` if you filter role mailboxes such as `info@`.
- `invalid` — reject or suppress (`syntax`, `reserved_domain`, `null_mx`, `domain_not_found`, `no_mail_route`, `unroutable_mx`).
- `unknown` — transient DNS failure (`dns_lookup_unavailable`); do not permanently suppress, retry later.

### 2. Register and verify an inbound reply domain

```bash
DOMAIN=$(jq -n --arg domain "$HOSTING_INBOUND_DOMAIN" \
  '{domain: $domain, emitContactEvent: true, deliverWebhook: false, retentionDays: 30}' |
  curl --fail-with-body --silent --show-error \
    --header @<(printf 'Authorization: Bearer %s\nContent-Type: application/json\n' "$HOSTING_API_TOKEN") \
    --data-binary @- \
    "${HOSTING_API_URL}/c/${HOSTING_COMPANY}/email/inbound-domains")

DOMAIN_ID=$(jq -er '.uuid' <<< "$DOMAIN")
jq '{uuid, domain, verificationHost, verificationToken, verifiedAt}' <<< "$DOMAIN"
```

Publish a DNS `TXT` record at `verificationHost` (`_custd-inbound.<domain>`) with the exact
`verificationToken` value, then verify ownership:

```bash
curl --fail-with-body --silent --show-error --request POST \
  --header @<(printf 'Authorization: Bearer %s\n' "$HOSTING_API_TOKEN") \
  "${HOSTING_API_URL}/c/${HOSTING_COMPANY}/email/inbound-domains/${DOMAIN_ID}/verify"
```

Expected response (`200 OK`):

```json
{
  "uuid": "019b1234-5678-7abc-8def-012345678901",
  "domain": "replies.example.test",
  "verifiedAt": "2026-12-11T19:00:00Z"
}
```

### 3. Update tracking & opt-in archive settings and read human vs automated metrics

Tracking and sent-message archiving are off by default. Update both with
[`tracking-settings.json`](tracking-settings.json):

```bash
curl --fail-with-body --silent --show-error --request PUT \
  --header @<(printf 'Authorization: Bearer %s\nContent-Type: application/json\n' "$HOSTING_API_TOKEN") \
  --data-binary @tracking-settings.json \
  "${HOSTING_API_URL}/c/${HOSTING_COMPANY}/email/tracking-settings"
```

Read engagement counts separated into human engagement and automated scanners/prefetchers
(optionally pass `--data-urlencode "journeyId=$HOSTING_JOURNEY_ID"`):

```bash
curl --fail-with-body --silent --show-error --get \
  --header @<(printf 'Authorization: Bearer %s\n' "$HOSTING_API_TOKEN") \
  "${HOSTING_API_URL}/c/${HOSTING_COMPANY}/email/tracking-metrics"
```

Expected response (`200 OK`):

```json
{
  "counts": {
    "humanOpens": 10,
    "automatedOpens": 2,
    "humanClicks": 4,
    "automatedClicks": 1
  },
  "byStep": [
    {
      "stepId": "welcome",
      "emailVersion": "a",
      "counts": {
        "humanOpens": 10,
        "automatedOpens": 2,
        "humanClicks": 4,
        "automatedClicks": 1
      }
    }
  ]
}
```

### 4. Create a lead-scoring rule and read scores

Create an event rule from [`lead-score-rule.json`](lead-score-rule.json):

```bash
curl --fail-with-body --silent --show-error \
  --header @<(printf 'Authorization: Bearer %s\nContent-Type: application/json\n' "$HOSTING_API_TOKEN") \
  --data-binary @lead-score-rule.json \
  "${HOSTING_API_URL}/c/${HOSTING_COMPANY}/email/lead-scoring/rules"
```

Read materialized contact scores:

```bash
curl --fail-with-body --silent --show-error --get \
  --header @<(printf 'Authorization: Bearer %s\n' "$HOSTING_API_TOKEN") \
  --data-urlencode "email=${HOSTING_CONTACT_EMAIL}" \
  --data-urlencode "limit=10" \
  "${HOSTING_API_URL}/c/${HOSTING_COMPANY}/email/lead-scoring/scores"
```

Expected response (`200 OK`):

```json
{
  "scores": [
    {
      "email": "sam@example.test",
      "score": 40,
      "updatedAt": "2026-12-11T19:05:00Z"
    }
  ]
}
```

### 5. Create a CRM sync connector, queue an idempotent sync, and revoke the connector

[`crm-connector.json`](crm-connector.json) maps target CRM keys to Hosting contact sources
(`email`, `score`, or `field.<key>`). Inject `credential` from an environment variable when your
endpoint requires an auth header; responses report `hasCredential: true` and never echo the secret
back.

```bash
CONNECTOR=$(jq --arg cred "${HOSTING_CRM_CREDENTIAL:-}" \
  'if $cred != "" then . + {credential: $cred} else . end' crm-connector.json |
  curl --fail-with-body --silent --show-error \
    --header @<(printf 'Authorization: Bearer %s\nContent-Type: application/json\n' "$HOSTING_API_TOKEN") \
    --data-binary @- \
    "${HOSTING_API_URL}/c/${HOSTING_COMPANY}/email/crm-connectors")

CONNECTOR_ID=$(jq -er '.uuid' <<< "$CONNECTOR")
```

Queue an idempotent sync delivery (`202 Accepted` — retrying with the same `idempotencyKey` returns
the same delivery without duplicating writes):

```bash
jq -n --arg email "$HOSTING_CONTACT_EMAIL" --arg key "$HOSTING_CRM_SYNC_KEY" \
  '{email: $email, idempotencyKey: $key}' |
  curl --fail-with-body --silent --show-error \
    --header @<(printf 'Authorization: Bearer %s\nContent-Type: application/json\n' "$HOSTING_API_TOKEN") \
    --data-binary @- \
    "${HOSTING_API_URL}/c/${HOSTING_COMPANY}/email/crm-connectors/${CONNECTOR_ID}/sync"
```

Expected response (`202 Accepted`):

```json
{
  "uuid": "019b1234-5678-7abc-8def-012345678902",
  "connectorId": "019b1234-5678-7abc-8def-012345678903",
  "idempotencyKey": "crm-sync-sam-example-1",
  "email": "sam@example.test",
  "state": "pending",
  "attemptCount": 0
}
```

Permanently revoke the connector when retiring an integration or rotating access:

```bash
curl --fail-with-body --silent --show-error --request POST \
  --header @<(printf 'Authorization: Bearer %s\n' "$HOSTING_API_TOKEN") \
  "${HOSTING_API_URL}/c/${HOSTING_COMPANY}/email/crm-connectors/${CONNECTOR_ID}/revoke"
```

Expected response (`200 OK`):

```json
{
  "uuid": "019b1234-5678-7abc-8def-012345678903",
  "enabled": false,
  "revokedAt": "2026-12-11T19:30:00Z"
}
```
