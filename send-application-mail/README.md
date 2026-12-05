# Send application mail

Send a receipt over authenticated SMTP or the Hosting HTTPS API using curl. The two examples use
different credentials. Choose the transport your application needs.

Before sending, activate a [sending package](https://hosting.haak.co/docs/send-application-mail),
register its sender domain and check DNS. Replace the example addresses in the message file you
use with a registered From address and a test inbox you control. The files ship with placeholder
addresses. Avoid real customer content in a test.

## Send over SMTP

Issue an SMTP credential under **Email → Sending and access → SMTP credentials**. Copy its host
and login from the one-time credential reveal. Run these commands from this directory with the
same envelope addresses you put in `message.eml`. Curl prompts for the SMTP password.

```bash
HOSTING_SMTP_HOST='mail4.hosting.haak.co'
HOSTING_SMTP_USERNAME='your-smtp-login'
HOSTING_MAIL_FROM='receipts@sender.example.test'
HOSTING_MAIL_TO='recipient@example.test'

curl --show-error --ssl-reqd \
  --url "smtps://${HOSTING_SMTP_HOST}:465" \
  --user "$HOSTING_SMTP_USERNAME" \
  --mail-from "$HOSTING_MAIL_FROM" \
  --mail-rcpt "$HOSTING_MAIL_TO" \
  --crlf --upload-file message.eml
```

If the credential reveal lists port 587 and your application uses STARTTLS, change the URL to
`smtp://${HOSTING_SMTP_HOST}:587` and keep `--ssl-reqd`. A successful submission means the relay
accepted the message. If the relay returns `451 4.7.1` for the rolling-hour limit, keep the message
in your application's queue and retry when there is capacity.

## Send over HTTPS

Create a [send-only credential](https://hosting.haak.co/docs/email#set-up-a-hosting-sender)
for the registered sender and set `HOSTING_EMAIL_TOKEN` from your application's secret store.
Edit the addresses in `message.json`. Choose an idempotency key that identifies this specific
message. The token is passed through standard input rather than in curl's arguments.

```bash
HOSTING_API_URL='https://hosting.haak.co/api/v1'
HOSTING_MESSAGE_KEY='example-order-1001-receipt'
: "${HOSTING_EMAIL_TOKEN:?Set the send-only token first}"

printf 'Authorization: Bearer %s\nIdempotency-Key: %s\nContent-Type: application/json\n' \
  "$HOSTING_EMAIL_TOKEN" "$HOSTING_MESSAGE_KEY" |
  curl --fail-with-body --silent --show-error \
    --header @- --data-binary @message.json "${HOSTING_API_URL}/email/submissions"
```

Save the returned message ID and recipient IDs. A `202` means Hosting accepted the submission.
If a request times out, retry with the same file and key to recover the same receipt. A change
to the message needs a new key.

## Preview, publish and test a template

This workflow requires template authoring to be enabled for your Hosting company. Run it from this
directory in Bash with curl and jq. Set `HOSTING_AUTHORING_TOKEN` to the Hosting token of a signed-in
company member who can manage email. Use the send-only credential from the HTTPS example for
`HOSTING_EMAIL_TOKEN`.

Preview [the example MJML draft](receipt-template.json) with its sample text values.

```bash
: "${HOSTING_API_URL:=https://hosting.haak.co/api/v1}"
HOSTING_COMPANY='your-company'
: "${HOSTING_AUTHORING_TOKEN:?Set the company authoring token first}"
HOSTING_TEMPLATE_URL="${HOSTING_API_URL}/c/${HOSTING_COMPANY}/email/campaign-templates"

PREVIEW=$(printf 'Authorization: Bearer %s\nContent-Type: application/json\n' "$HOSTING_AUTHORING_TOKEN" |
  curl --fail-with-body --silent --show-error --header @- \
    --data-binary @receipt-template.json "$HOSTING_TEMPLATE_URL/preview") &&
  printf '%s\n' "$PREVIEW" | jq -e '{subject, text, revision}'
```

After reviewing the preview, publish the same draft with its preview revision. If you edit the
draft or its sample values, preview it again before publishing.

```bash
PREVIEW_REVISION=$(printf '%s\n' "$PREVIEW" | jq -er '.revision') &&
PUBLISHED=$(jq --arg revision "$PREVIEW_REVISION" '. + {previewRevision: $revision}' receipt-template.json |
  curl --fail-with-body --silent --show-error \
    --header @<(printf 'Authorization: Bearer %s\nContent-Type: application/json\n' "$HOSTING_AUTHORING_TOKEN") \
    --data-binary @- "$HOSTING_TEMPLATE_URL/publish") &&
  PUBLISHED_REVISION=$(printf '%s\n' "$PUBLISHED" | jq -er '.revision')
```

To check the exact published revision with sample values before sending, use Hosting CLI 1.0.994
or later. In a signed-in CLI session, run:

```bash
: "${PUBLISHED_REVISION:?Set the published revision first}"
jq '{slots: .values}' receipt-template.json > receipt-preview-samples.json
hostingctl email campaign-template preview-revision "$PUBLISHED_REVISION" \
  --company "$HOSTING_COMPANY" --file receipt-preview-samples.json
```

Set the From address to a registered sender and use a test inbox you control. The test send uses
the published revision and supplies plain-text values for its two variables.

```bash
HOSTING_MAIL_FROM='receipts@sender.example.test'
HOSTING_MAIL_TO='recipient@example.test'
HOSTING_MESSAGE_KEY='template-test-example-42'
: "${HOSTING_EMAIL_TOKEN:?Set the send-only token first}"
: "${PUBLISHED_REVISION:?Publish the preview first}"

jq -n --arg from "$HOSTING_MAIL_FROM" --arg to "$HOSTING_MAIL_TO" --arg revision "$PUBLISHED_REVISION" \
  '{from: $from, recipients: [$to], tag: "Example_Receipt",
    template: {revision: $revision, slots: {name: "Sam", reference: "EXAMPLE-42"}}}' |
  curl --fail-with-body --silent --show-error \
    --header @<(printf 'Authorization: Bearer %s\nIdempotency-Key: %s\nContent-Type: application/json\n' \
      "$HOSTING_EMAIL_TOKEN" "$HOSTING_MESSAGE_KEY") \
    --data-binary @- "${HOSTING_API_URL}/email/submissions"
```

Keep the returned message ID to check delivery. If the submission times out, retry with the same
revision, values and idempotency key. Use a new key for a new test message.

## Check delivery

In the Hosting panel open **Email → Sending and access → Sending activity**, then find the
submission by day. For an HTTPS submission, you can also look it up using the returned message ID.
If your sending package has a Custd report, open it from the receipt to see its recipient outcomes.

The template submission uses the tag `Example_Receipt`. To apply the same tag to the SMTP
example, add `X-Hosting-Email-Tag: Example_Receipt` above the blank line in `message.eml`.
For the inline HTTPS example, add `"tag": "Example_Receipt"` to `message.json` before the first send.
Tags use 1–64 letters, digits, underscores or hyphens and are case-sensitive. Then use the same
tag in sending activity and the delivery report, including when preparing a CSV.

```bash
hostingctl email sending-activity list --company "$HOSTING_COMPANY" --date YYYY-MM-DD --tag Example_Receipt
hostingctl email delivery-report --company "$HOSTING_COMPANY" --days 14 --tag Example_Receipt
```

Replace `YYYY-MM-DD` with the UTC date of the send.

### Match a route-filtered CSV to the report

These commands were checked with Hosting CLI 1.0.993. Check your version with
`hostingctl --version` and update with `hostingctl update` if the export command is missing. In **Delivery report**,
select the same **Message tag**, **Delivery route**, and date range before choosing **Prepare CSV**.
For a receipt sent on a dedicated pair, use the same filters in both CLI commands:

```bash
hostingctl email delivery-report --company "$HOSTING_COMPANY" --days 14 --tag Example_Receipt --route dedicated
hostingctl email delivery-report-export create --company "$HOSTING_COMPANY" \
  --days 14 --tag Example_Receipt --route dedicated --confirm
```

Copy the returned export UUID into `HOSTING_EXPORT_ID`. Once the status is complete, download to
a new file:

```bash
hostingctl email delivery-report-export status "$HOSTING_EXPORT_ID" --company "$HOSTING_COMPANY"
hostingctl email delivery-report-export download "$HOSTING_EXPORT_ID" --company "$HOSTING_COMPANY" --out receipt-delivery.csv
```

Compare the CSV and report for the same UTC window. If the report is still ingesting outcomes, wait
for it to catch up before comparing. Clear the route filter to include older outcomes without a recorded route.

To read the same report from an API client, use a Hosting account token for a member with email
view permission. Keep the token in `HOSTING_REPORT_TOKEN`. The send-only token from the HTTPS
example is scoped to submission. Replace the company and message placeholders with your company
slug and the ID returned by submission.

```bash
HOSTING_API_URL='https://hosting.haak.co/api/v1'
HOSTING_COMPANY='your-company'
HOSTING_MESSAGE_ID='00000000-0000-7000-8000-000000000000'
: "${HOSTING_REPORT_TOKEN:?Set the company report token first}"

printf 'Authorization: Bearer %s\n' "$HOSTING_REPORT_TOKEN" |
  curl --fail-with-body --silent --show-error --header @- \
    "${HOSTING_API_URL}/c/${HOSTING_COMPANY}/email/delivery-report?rangeDays=7"

printf 'Authorization: Bearer %s\n' "$HOSTING_REPORT_TOKEN" |
  curl --fail-with-body --silent --show-error --header @- \
    "${HOSTING_API_URL}/c/${HOSTING_COMPANY}/email/delivery-report/messages/${HOSTING_MESSAGE_ID}"
```

The first response counts recorded outcomes by day. A recipient can be deferred and later accepted,
so those counts can include more than one outcome per recipient. The second response gives the
latest reported outcome for each returned recipient ID. Check `available`, `complete` on the message
report, and the `trust` information before drawing conclusions. A receiving server's acceptance
records an SMTP handoff. Inbox placement is outside this report.

## Verify a signed delivery webhook

Register a destination in the [Hosting delivery webhook guide](https://hosting.haak.co/docs/send-application-mail#receive-signed-delivery-events)
and store the issued secret as `HOSTING_WEBHOOK_SIGNING_SECRET` in your application. Use
[the Python verifier](./verify-delivery-webhook.py) with the three headers and the raw body:

```bash
python3 verify-delivery-webhook.py "$WEBHOOK_ID" "$WEBHOOK_TIMESTAMP" "$WEBHOOK_SIGNATURE" < body.json
```

Exit status zero means the signature matches and the timestamp is fresh. Do not reformat the body
before verification. Record the event ID before returning HTTP `2xx` and ignore IDs you have
already processed. A retry or replay arrives with the same ID and a new signature.
