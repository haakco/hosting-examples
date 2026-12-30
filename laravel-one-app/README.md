# A whole Laravel product in one application

Pages, API, Horizon, the scheduler, Reverb and the migrations, in one application on one address. Copy these files into
your Laravel repository and every push deploys itself.

| File | What it does |
| --- | --- |
| `hosting.yaml` | The application, its processes, its database and its queue store |
| `Caddyfile` | The front door: Laravel answers everything, except the WebSocket path, which goes to Reverb |
| `hosting-build.sh` | Builds the pages with Vite |
| `.github/workflows/hosting-deploy.yml` | Applies, builds, migrates and deploys on every push to `main` |

| Piece | In `hosting.yaml` |
| --- | --- |
| Pages and API | `run` |
| Horizon, the scheduler, Reverb | `workers` |
| Migrations | `release` |

**Do not make an application for Horizon, the scheduler, Reverb or the front end.** They are processes of this one.

## What your repository needs

Laravel with `laravel/horizon` and `laravel/reverb`, and both `composer.lock` and `package-lock.json` committed. In a new
Laravel project:

```bash
composer require laravel/horizon && php artisan horizon:install
php artisan install:broadcasting --reverb   # also adds laravel-echo and pusher-js; let it build
npm install                                  # writes package-lock.json
```

One change to `resources/js/echo.js`. The address is not known when the pages are built, so use the one the visitor is on:

```js
wsHost: import.meta.env.VITE_REVERB_HOST || window.location.hostname,
```

To open Horizon's dashboard on the live site, name who may see it in `app/Providers/HorizonServiceProvider.php`.

## Good to know

- **Every process lists every setting.** Laravel reads its settings each time a process starts, and a process gets only
  what it names. Add a setting to all of them, or the queue worker behaves differently from the site.
- **`REVERB_APP_KEY` is public,** because browsers send it. It appears once more under `publicEnv`, for the Vite build.
  Change `my-app` and `my-app-live` to names of your own.
- **Laravel reaches Reverb at `127.0.0.1:6001`,** not at the public address. The processes run beside each other, and only
  `/app/*` is open to browsers.
- **Hosting makes `APP_KEY` and the Reverb secret** on the first deploy. For an existing application, set your own
  `app_key` before you deploy, or it cannot read its encrypted data:
  `hostingctl environment secret write <env> --key app_key --value-source file --value-file ~/app-key --confirm`.
- **No Horizon or Reverb?** Take that worker out. With neither, the `queue` service can go too: use
  `QUEUE_CONNECTION: database` with `[php, artisan, "queue:work"]`, and `database` for the cache and sessions.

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

## Remove it

```bash
hostingctl cancellation request <env> --reason "example finished" --timing now --generation <n> --confirm   # <n> is in `environment show`
hostingctl company deploy-credentials revoke <credential> --confirm
```
