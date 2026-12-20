# CI workflows for custom container images

Copy one of these workflows into `.github/workflows/hosting-deploy.yml` in your application repository.
Every workflow builds `linux/amd64` (what Hosting runs), with a commented `linux/amd64,linux/arm64` line for
teams whose developers run the same image on Apple silicon.

To generate a workflow pre-filled for your company, environment, application and registry (no API calls), run:

```bash
hostingctl ci init \
  --provider github-actions \
  --registry ghcr \
  --company <your-company> \
  --environment <environment-uuid> \
  --application <application-uuid> \
  --image ghcr.io/<your-org>/<your-app>
```

Pass `--provider gitlab-ci` for GitLab CI, or `--deploy-mode auto-deploy` to omit the deploy step.

## Files

| File | Registry | Deploy trigger |
| --- | --- | --- |
| [`github-actions-ghcr-deploy.yml`](github-actions-ghcr-deploy.yml) | GHCR (`ghcr.io`) | Explicit `prepare-image --wait --confirm` step |
| [`github-actions-dockerhub-deploy.yml`](github-actions-dockerhub-deploy.yml) | Docker Hub (`docker.io`) | Explicit `prepare-image --wait --confirm` step |
| [`github-actions-ghcr-auto-deploy.yml`](github-actions-ghcr-auto-deploy.yml) | GHCR (`ghcr.io`) | Push only; Hosting deploys when `image.autoDeploy: deploy` is set |

## One-time setup (deploy step workflows)

Create a company-wide deploy credential (the secret is shown once) and store both values as repository secrets:

```bash
hostingctl company deploy-credentials create "GitHub Actions" --company <your-company> --confirm
gh secret set HOSTINGCTL_DEPLOY_CLIENT_ID
gh secret set HOSTINGCTL_DEPLOY_CLIENT_SECRET
```

For Docker Hub (or another private registry), also store `REGISTRY_USERNAME` and `REGISTRY_PASSWORD`.
Replace `<company>`, `<environment-uuid>`, `<application-uuid>`, and the image name inside the copied file.

## Auto-deploy workflow

If you use `github-actions-ghcr-auto-deploy.yml`, omit the deploy-credential secrets and opt the application in
inside `hosting.yaml` (schema `1.33` or later):

```yaml
applications:
  web:
    runtime: client_image
    image:
      registryHost: ghcr.io
      repository: <your-org>/<your-app>
      reference: latest
      autoDeploy: deploy
```
