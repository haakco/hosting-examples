# Hosting examples

Worked examples for [HaakCo Hosting](https://github.com/haakco). Deployment examples include a
`hosting.yaml` and commands from setup to removal. Integration examples show how an application
uses a Hosting service.

| Example | Shows | Deployable |
| --- | --- | --- |
| [`single-image-web`](single-image-web/) | The smallest web application: one image, one port, a readiness path | Yes, schema `1.24` |
| [`postgres-custom-image`](postgres-custom-image/) | Your own PostgreSQL image, run as one of your applications, with one extra extension | Yes, schema `1.25` |
| [`api-and-own-database`](api-and-own-database/) | An API and its own PostgreSQL: a reference, a private port, two disks and a nightly task | Yes, schema `1.25` |
| [`node-and-headless-browser`](node-and-headless-browser/) | A Node application built from source driving a private headless browser image by reference | Yes, schema `1.28` |
| [`one-app-many-processes`](one-app-many-processes/) | A whole product in one application: pages, API, live updates, queue worker, nightly job and migrations, deployed on every push | Yes, schema `1.35` |
| [`laravel-one-app`](laravel-one-app/) | The same for Laravel: Horizon, the scheduler and Reverb beside the site, deployed on every push | Yes, schema `1.35` |
| [`send-application-mail`](send-application-mail/) | Send over SMTP or HTTPS, publish a receipt template, and read delivery reports | Integration example |
| [`send-newsletter`](send-newsletter/) | Collect confirmed subscribers and send them a newsletter | Integration example |
| [`email-journeys`](email-journeys/) | Run a two-version (A/B) email journey with wait, condition, goal, and idempotent contact events | Integration example |
| [`email-automation-and-crm`](email-automation-and-crm/) | Check addresses, verify an inbound reply domain, configure tracking/archiving, score leads, and sync a CRM connector | Integration example |
| [`ci-workflows`](ci-workflows/) | Copyable GitHub Actions workflows to build (`linux/amd64`), push, and deploy images to Hosting | CI templates |

## Deploy on every push

Copy the `hosting-deploy.yml` workflow from [`one-app-many-processes`](one-app-many-processes/) or
[`laravel-one-app`](laravel-one-app/). It applies `hosting.yaml`, builds your code, runs the migrations and deploys, with
one command: `hostingctl environment setup`. If you build your own image instead, use [`ci-workflows`](ci-workflows/).

## The `hostingctl` deployment sequence

Deployment examples follow the same steps; its README has the exact commands. Your Hosting company needs
some of its package storage assigned to object storage before you import an image. Hosting uses that
allocation for imported images and rollback copies. If your company already has object storage, reuse
its allocation. Otherwise, use `hostingctl storage add --help` and select `--mode package` to assign
capacity from your existing package.

1. Install and sign in: `npm i -g @haakco/hostingctl`, then `hostingctl login --company <your-company>`.
2. Pick an environment (`hostingctl environments`) or create one (`hostingctl environment create --name …`).
3. For a private image, add a registry connection (`hostingctl registry-connections add …`) and `check` it.
4. Review and apply: `hostingctl environment configuration preview <env> --file hosting.yaml`, then
   `apply` with `--dry-run` before `--confirm`.
5. Import and deploy each image: `hostingctl application prepare-image <env> <app> --wait --confirm`
   (or run `prepare-image --confirm` followed by `application deploy --confirm`).
6. Status and logs: `hostingctl environment show <env>`, `hostingctl logs live <env> --application <app>`.
7. What the environment may reference: `hostingctl environment references <env>`.
8. Make one change, preview and apply it again.
9. Remove everything: `hostingctl application remove`, or `hostingctl cancellation request` for an environment
   made for the example, and revoke then remove the registry connection.

Every write takes `--dry-run` to describe the change and send nothing, then `--confirm` to make it.

## Your images, your licences, your backups

You are responsible for the licences of every image you import. A database you run in your own image is
yours to back up: Hosting keeps its disk but does not back it up, and copying a running database's files is
not a backup. Use `pg_dump` into a dumps disk or your own bucket, or use a managed database, where Hosting
owns backups.

## Checks

CI builds every `Dockerfile`, starts each example's images, and validates every `hosting.yaml` against the
schema Hosting publishes for its `version` (`https://hosting.haak.co/api/v1/hosting/schemas/<version>`). Run the
schema check locally with `scripts/validate-hosting-yaml.sh`.
