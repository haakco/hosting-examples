# A Node application and a headless browser

A Node application Hosting builds from your source, turning a page into a PDF with a headless browser that
runs beside it as a private container image. The application names the browser by reference. Nothing public
sits in front of the browser: no proxy, no address of its own, no shared key.

**Why a second application?** Hosting's Node runtime carries no Chromium, so the browser runs as its own
image and your application drives it over the network.

## What is in it

| Path | What it is |
| --- | --- |
| `hosting.yaml` | The `site` application built from source and the private `browser` image |
| `site/` | A dependency-free Node server: `GET /` returns a PDF, `GET /up` answers 200 once the browser answers |
| `browser` | The public [`chromedp/headless-shell`](https://hub.docker.com/r/chromedp/headless-shell) image, unchanged |

What Hosting infers, so the document does not say it:

| You write | Hosting works out |
| --- | --- |
| `run: {port: 9222, protocol: tcp}` | `browser` is private: no public route, ready when the port accepts a connection |
| `BROWSER_URL: {service: browser, field: url}` | `<browser host>:9222`, and `site` may reach `browser` |
| `run: {port: 3000, healthPath: /up}` | `site` is public, and a deploy waits until it can reach the browser |

**Connect by address, not by name.** Chrome's DevTools endpoint answers only when the request's `Host`
header is an IP address or `localhost`; by name it answers 500. `site/server.js` resolves the host first and connects to the address.
A client library such as Puppeteer or Playwright needs the same: resolve, then pass
`http://<address>:9222` as the browser URL.

**Who else can reach the browser?** Applications built from source that are not replicated share one Pod per
environment, so the others in that Pod can connect too, though only `site` is given the address. Applications
that do not reference it and run on their own are refused.

## Try it locally

```bash
docker network create example
docker run -d --name browser --network example chromedp/headless-shell:latest
docker run -d --name site --network example -p 3000:3000 -e BROWSER_URL=browser:9222 \
  -v "$PWD/site:/app:ro" -w /app node:24-alpine node server.js
until curl -fsS localhost:3000/up; do sleep 1; done
curl -fsS localhost:3000/ -o page.pdf
docker rm -f site browser && docker network rm example
```

## Use it on Hosting

Before importing, check the [object storage prerequisite](../README.md#the-hostingctl-deployment-sequence).

`<env>` is the environment's uuid and `<site>`/`<browser>` the applications' uuids, as `hostingctl environments`
and `hostingctl application list <env>` print them. Every write takes `--dry-run` to describe the change and
send nothing, then `--confirm` to make it.

```bash
# 1. Install and sign in
npm i -g @haakco/hostingctl
hostingctl login --company <your-company>

# 2. Pick an environment, or create one for this example
hostingctl environments
hostingctl environment create --name "Node and headless browser" --package empty_environment --confirm

# 3. Review and apply
hostingctl environment configuration preview <env> --file hosting.yaml
hostingctl environment configuration save <env> --file hosting.yaml --confirm
hostingctl environment configuration apply <env> --file hosting.yaml --wait --confirm
hostingctl application list <env>

# 4. Import and deploy the browser first, so the application finds it
hostingctl application prepare-image <env> <browser> --confirm
hostingctl application deployment <env> <browser>          # wait for the prepared release to show ready
hostingctl application deploy <env> <browser> <release> --confirm

# 5. Build and deploy the application from a ZIP of `site/` (package.json at the ZIP's root)
(cd site && zip -qr ../site.zip .)
hostingctl application source-upload <env> <site> --file site.zip --confirm
hostingctl application build <env> <site> --source-upload <upload> --wait --confirm

# 6. See it work
hostingctl application show <env> <site> --json            # the generated address is in this answer
curl -fsS https://<address>/ -o page.pdf
```

To build from GitHub instead of a ZIP, bind the repository with `hostingctl application source-bind` and set
`source.root` to the folder that holds `package.json`.

### Remove everything

```bash
# An environment you picked: remove both applications, the one that references first
hostingctl application remove <env> <site> --confirm
hostingctl application remove <env> <browser> --confirm

# An environment you created for this example: cancel it now (--generation is in `environment show`)
hostingctl cancellation request <env> --reason "example finished" --timing now --generation <n> --confirm
rm site.zip
```
