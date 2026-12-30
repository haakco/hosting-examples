# One application, many processes, one address

A whole product in one application: web pages, an API, live updates, a queue worker, a nightly job and database
migrations. It has one address, one build and one release, and it deploys itself on every push.

It is written in Node.js, and the shape is the same in every language: see [Other languages](#other-languages). For
Laravel, start from [`laravel-one-app`](../laravel-one-app/).

## Which piece goes where

| Piece | In `hosting.yaml` | Here |
| --- | --- | --- |
| Web pages | `build` makes them, the web process serves them | `frontend/`, copied to `api/public` by `api/hosting-build.sh` |
| API | `run`, on `/api` | `api/server.js` |
| Live updates | `run`, on `/ws` | `api/server.js` |
| Queue worker | `workers` | `api/worker.js` |
| Scheduled job | `cron` | `api/cleanup.js` |
| Database migrations | `release` | `api/migrate.js` |

**Do not make an application for each piece.** Each application gets an address, a build and settings of its own, and
you then need path routes to make them look like one site. A front end in its own folder, a worker or a WebSocket
server is still part of the same application.

Three things that are easy to miss:

- **A process gets only the settings it names.** `DATABASE_URL` is listed again under each one.
- **The pages use relative addresses** (`/api/messages`, `/ws`), so one build works on every domain.
- **Processes talk through the database or a queue store,** not through memory: the worker tells the web process that a
  message is done with a PostgreSQL notification.

## Try it locally

```bash
docker network create example
docker run -d --name db --network example -e POSTGRES_PASSWORD=ci postgres:18-alpine
run() {
  docker run --network example -v "$PWD:/src" -w /src/api \
    -e DATABASE_URL=postgres://postgres:ci@db:5432/postgres "$@"
}
run --rm node:26-alpine sh -c "npm ci && sh hosting-build.sh"
run --rm node:26-alpine node migrate.js
run -d --name worker node:26-alpine node worker.js
run -d --name web -p 3000:3000 node:26-alpine node server.js
# open http://localhost:3000
docker rm -f web worker db && docker network rm example
```

## Deploy it, then let every push deploy itself

You do the first three steps once. Every write takes `--dry-run` to describe the change and send nothing, then
`--confirm` to make it.

**1. Make the environment and its servers.** `hosting.yaml` uses the servers of the environment; it does not add them.

```bash
npm i -g @haakco/hostingctl
hostingctl login --company <your-company>
hostingctl environment create --name "My app" --package empty_environment --confirm   # prints the uuid, <env> below
hostingctl environment service-add <env> postgres --name database --confirm
```

**2. Give GitHub its own login.** It can deploy and nobody can sign in with it. The secret is shown once.

```bash
hostingctl company deploy-credentials create "GitHub Actions" --company <your-company> --confirm
gh secret set HOSTINGCTL_DEPLOY_CLIENT_ID
gh secret set HOSTINGCTL_DEPLOY_CLIENT_SECRET
gh variable set HOSTING_COMPANY --body <your-company>
gh variable set HOSTING_ENVIRONMENT --body <env>
```

**3. Push to `main`.** [`.github/workflows/hosting-deploy.yml`](.github/workflows/hosting-deploy.yml) runs one command:

```bash
hostingctl environment setup --environment <env> --file hosting.yaml --source-dir . --confirm
```

It takes about five minutes the first time. It applies `hosting.yaml`, sends the commit, builds it, runs the migrations, deploys, and waits until the site is
ready. So a change to the code and a change to `hosting.yaml` both go live with a push. A failed build or migration
fails the job and leaves the running release in place. Run the same command yourself to deploy from your own machine.

`hostingctl application list <env>` prints the address of the site.

**Use one way to deploy.** If you connect the repository in the panel and tick **Deploy automatically when this branch
changes**, leave this workflow out. That way deploys your code, but `hosting.yaml` changes wait until you apply them.

## Other languages

Change `runtime`, the build and the commands. The rest stays:

| Language | `build.install` | `run.command` | A worker |
| --- | --- | --- | --- |
| Python | `[pip, install, -r, requirements.txt]` | `[gunicorn, app:app]` | `[python, worker.py]` |
| Go | `[go, mod, download]` | `[bin/server]` | `[bin/server, worker]` |
| Rust | `[cargo, fetch]` | `[bin/server]` | `[bin/server, worker]` |

Node.js and npm are in every build image, so `hosting-build.sh` can build the pages whatever the language. A program
that needs its own port, such as a page renderer, runs as a worker, and the web process passes requests on to it:
[a helper process behind your web process](https://hosting.haak.co/docs/configuration#a-helper-process-behind-your-web-process).

## Remove it

```bash
hostingctl cancellation request <env> --reason "example finished" --timing now --generation <n> --confirm   # <n> is in `environment show`
hostingctl company deploy-credentials revoke <credential> --confirm
```
