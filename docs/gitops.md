# GitOps with Argo CD (GC-07)

Nobody runs `kubectl apply` or `helm upgrade` against the cluster for the app.
The cluster state is whatever this repository says.

```mermaid
flowchart LR
  CI[ci.yml on develop<br/>build, scan, sign] -->|image-ref artifact| PR[promote-dev.yml<br/>PR: pin digest in values-dev.yaml]
  PR -->|merge| GIT[(develop)]
  GIT -->|auto-sync| DEV[greencity-dev]
  MAIN[(main)] -->|manual sync| PROD[greencity-prod]
  KY[Kyverno verifyImages] -. admission .-> DEV
  KY -. admission .-> PROD
  ESO[External Secrets Operator] -->|Secret Manager| DEV
  ESO --> PROD
```

## Layout

| Path | What |
|---|---|
| `deploy/argocd/install/values.yaml` | Argo CD Helm values (chart `argo-cd` 10.18.0 = Argo CD v3.6.1). Installed once by hand |
| `deploy/argocd/projects/` | `AppProject`s: `platform` (add-ons) and `greencity` (only this repo, only `greencity-dev`/`greencity-prod`) |
| `deploy/argocd/root.yaml` | App-of-apps, watches `deploy/argocd/` |
| `deploy/argocd/apps/` | `external-secrets` 2.15.0, `reloader` 2.2.20, `kyverno` 3.10.0 (all pinned), `cluster-config`, `greencity-dev` (auto-sync, self-heal, prune), `greencity-prod` (manual) |
| `deploy/cluster/` | `ClusterSecretStore` `gcp-secret-manager` (Workload Identity, no keys), Kyverno `verifyImages` policy |

Gateway API is built into GKE, so there is no ingress controller chart. cert-manager is
not needed: certificates are Google-managed (Certificate Manager, GC-05).

## First install

The project id `greencity-devsecops` is already filled in; replace the `example.com`
hostnames in the chart values first.

```bash
gcloud container clusters get-credentials gc-dev --location europe-central2-a --dns-endpoint --configuration=greencity
helm repo add argo https://argoproj.github.io/argo-helm
helm install argocd argo/argo-cd -n argocd --create-namespace --version 10.18.0 -f deploy/argocd/install/values.yaml
kubectl apply -f deploy/argocd/projects/
kubectl apply -f deploy/argocd/root.yaml
```

Sync waves: add-ons (`-20`) -> `cluster-config` (`-10`) -> applications (`0`).

## Access and hardening

* The UI is **not public**: `kubectl -n argocd port-forward svc/argocd-server 8081:443`
  then https://localhost:8081 (or IAP on a separate Gateway later).
* Rotate the initial admin password right away, then delete the bootstrap secret:
  ```bash
  argocd login localhost:8081 --username admin --password "$(kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d)"
  argocd account update-password
  kubectl -n argocd delete secret argocd-initial-admin-secret
  ```
* SSO: create a GitHub OAuth app, store its secret in `argocd-secret` key
  `dex.github.clientSecret`, uncomment `dex.config` and `policy.csv` in
  `install/values.yaml`, `dex.enabled: true`, `helm upgrade`, verify the login, then set
  `admin.enabled: "false"`.
* `exec.enabled` and anonymous access are off; the default role is read-only.
* The `greencity` project can deploy only from `https://github.com/mainocean/GreenCity.git`
  into `greencity-dev` and `greencity-prod`; namespaces get
  `pod-security.kubernetes.io/enforce: restricted` and `image-verification: enforced`
  through `managedNamespaceMetadata`.

## Image promotion

* **Dev:** `promote-dev.yml` runs after a successful `ci` run on `develop`, reads the
  `image-ref` artifact (`...@sha256:...`), validates its format, pins it in
  `greencity-chart/values-dev.yaml` and opens a PR from `promote/dev`. Merge it, Argo CD
  syncs. PRs opened with `GITHUB_TOKEN` do not trigger other workflows, so required
  checks would never report; add a fine-grained PAT `PROMOTION_TOKEN` (this repo
  only, Contents + Pull requests: write) to make the checks run.
* **Prod:** a PR into `main` that sets the same digest in `values-prod.yaml`; after the
  merge press **Sync** on `greencity-prod`.
* Argo CD Image Updater (digest strategy) is the alternative; it needs a Git write
  credential inside the cluster, which is why the PR-based flow was chosen.

## Admission: only signed images

Kyverno `greencity-verify-images` (Enforce) in namespaces labelled
`image-verification=enforced`:

1. images must come from `europe-central2-docker.pkg.dev/<project>/greencity/`;
2. each image must carry a cosign **keyless** signature whose certificate identity is
   `https://github.com/mainocean/GreenCity/.github/workflows/ci.yml@refs/heads/(develop|main)`
   issued by `https://token.actions.githubusercontent.com` (recorded in Rekor);
3. tags are rewritten to the verified digest.

Kyverno reads signatures from Artifact Registry as
`ns/kyverno/sa/kyverno-admission-controller` through Workload Identity
(`artifactregistry.reader`, `infra/modules/iam`). Binary Authorization is the managed
alternative; Kyverno was chosen because the same policy can be tested locally.

Test the policy (a pod from Docker Hub must be rejected):

```bash
kubectl -n greencity-dev run test --image=nginx:1.27 --restart=Never
```
