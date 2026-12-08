# Send a newsletter

Collect subscribers who confirm by email, then send them a newsletter. It goes out through the
[sending package](https://hosting.haak.co/docs/send-application-mail) and domain you already have.

You need an active package with a verified sender domain, permission to manage your company's email,
`jq`, and Hosting CLI 1.0.1013 or later. Run these commands from this directory in Bash.

```bash
hostingctl update
export HOSTINGCTL_COMPANY='your-company'
```

Commands with `--confirm` make a change. Use `--dry-run` instead to see the change first.

## 1. Collect subscribers

Open the signup form, create a list and get its signup page:

```bash
hostingctl email audience signup-form open --confirm
hostingctl email audience create-list 'Monthly news' --confirm

LIST=$(hostingctl email audience show --json |
  jq -ec '.audience.lists[] | select(.name == "Monthly news")') &&
LIST_UUID=$(jq -er '.uuid' <<< "$LIST") &&
jq -er '.signupUrl' <<< "$LIST"
```

Open that page, sign up with a test inbox you control, and choose the link in the confirmation email.
Nobody gets a newsletter until they confirm.

## 2. Publish the email

Edit [`newsletter-template.json`](newsletter-template.json), preview it, then publish what you previewed:

```bash
PREVIEW=$(hostingctl email campaign-template preview --file newsletter-template.json --json) &&
jq '.preview | {subject, text}' <<< "$PREVIEW"
```

```bash
REVISION=$(jq -er '.preview.revision' <<< "$PREVIEW") &&
hostingctl email campaign-template publish --file newsletter-template.json \
  --preview-revision "$REVISION" --confirm
```

## 3. Send it

This schedules the newsletter for now. `sendAt` can be up to seven days ahead, and everyone gets the same `slots` values.

```bash
jq -n --arg uuid "$(uuidgen | tr 'A-F' 'a-f')" --arg revision "$REVISION" --arg list "$LIST_UUID" \
  --arg sendAt "$(date -u +%Y-%m-%dT%H:%M:%S+00:00)" \
  '{uuid: $uuid, revision: $revision, listUuid: $list, sendAt: $sendAt, slots: {month: "January"}}' \
  > newsletter.json

hostingctl email newsletter send --file newsletter.json --confirm
```

If the command times out, run it again with the same `newsletter.json`. Nobody gets it twice.

## 4. See how it went

```bash
hostingctl email newsletter list
```

Each line starts with the newsletter's UUID and shows how many emails have been sent. To stop the rest:

```bash
hostingctl email newsletter cancel "$(jq -r .uuid newsletter.json)" --confirm
```

Every email has a one-click unsubscribe. Anyone who unsubscribes before their email goes out does not
get it, and they still get your receipts and other mail.

A newsletter goes to at most 1,000 people. It leaves part of your package's hourly limit free for
your other mail, so a large one can take a while.
