# GitOps with Argo CD (GC-07)

Nobody runs `kubectl apply` or `helm upgrade` against the cluster for the app.
The cluster state is whatever this repository says.

```mermaid
flowchart LR
  CI[ci.yml on develop<br/>build, scan, sign] -->|image-ref artifact| PR[promote-dev.yml<br/>PR: pin digest in values-dev.yaml]
  PR -->|merge| GIT[(develop)]
  GIT -->|auto-sync| DEV[greencity-dev]
  MAIN[(main)] -->|manual sync| PROD[greencity-prod]
  KY[Kyverno image policies] -. admission .-> DEV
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
| `deploy/argocd/apps/` | `external-secrets` 2.15.0, `reloader` 2.2.20, `kyverno` 3.10.0, `cert-manager` v1.21.3 (all pinned), `cluster-config`, `greencity-dev` (auto-sync, self-heal, prune), `greencity-prod` (manual) |
| `deploy/cluster/` | `ClusterSecretStore` `gcp-secret-manager` (Workload Identity, no keys), Kyverno image policies, Let's Encrypt `ClusterIssuer`s, the shared `Gateway` |

## Applications

![Argo CD: what each Application does](images/argocd-apps.png)

| Application | Project | Source | What it does |
|---|---|---|---|
| `root` | platform | `deploy/argocd` | App of apps: reads `deploy/argocd/` in this repo and creates every other Application |
| `cert-manager` | platform | chart `cert-manager` v1.21.3 | Issues and renews Let's Encrypt TLS certificates, so the site is served over HTTPS |
| `external-secrets` | platform | chart `external-secrets` 2.15.0 | Copies secrets (DB password, API keys) from GCP Secret Manager into Kubernetes Secrets |
| `reloader` | platform | chart `reloader` 2.2.20 | Restarts pods when their Secrets or ConfigMaps change |
| `kyverno` | platform | chart `kyverno` 3.10.0 | Image gate: admits only images from our Artifact Registry, signed by our CI |
| `cluster-config` | platform | `deploy/cluster` | Cluster settings: the `Gateway` (the only load balancer), `ClusterIssuer`s, `ClusterSecretStore`, Kyverno policies |
| `greencity-dev` | greencity | `greencity-chart`, branch `develop` | The GreenCity app in dev, synced automatically |
| `greencity-prod` | greencity | `greencity-chart`, branch `main` | The GreenCity app in prod, synced only by hand with the Sync button |

The add-ons (`sync-wave: -20`) come up first, then `cluster-config` (`-10`), then the app.

## Gateway and TLS

Gateway API is built into GKE, so there is no ingress controller chart. There is one
shared `Gateway` `greencity` in the namespace `gateway` (`deploy/cluster/gateway.yaml`):
a global external Application Load Balancer on the reserved static IP `gc-dev-gateway`,
listeners `http` (80) and `https` (443) for `greencity.<ip>.sslip.io`. The chart only
adds an `HTTPRoute` to it (`gateway.create: false`); only `greencity-dev` may attach to
the `https` listener.

TLS comes from **cert-manager + Let's Encrypt**, HTTP-01 through the `http` listener.
The `Certificate` `greencity-dev-tls` is declared explicitly in `gateway.yaml` with
`cert-manager.io/issue-temporary-certificate: "true"`: cert-manager writes a
self-signed certificate into the Secret at once, and the Let's Encrypt one replaces it.
Not the `cert-manager.io/cluster-issuer` annotation on the Gateway: its shim does not
pass the temporary-certificate flag on, and GKE does not program any listener of a
Gateway whose TLS Secret is missing (`GWCER102`), so the HTTP-01 challenge could never
reach the solver (seen on 02.12). Why the Gateway has its own namespace: the
ACME solver pod (upstream image) runs next to the certificate, and Kyverno would reject
it in `greencity-dev`. The VPC firewall lets load balancer traffic reach the solver on
port 8089 (`infra/modules/network`).

Start with `letsencrypt-staging` (untrusted, but no rate-limit risk), then change the
certificate's `issuerRef` to `letsencrypt-prod` once it is `Ready`:

```bash
kubectl -n gateway get certificate,challenge
kubectl -n gateway describe certificate greencity-dev-tls
curl -skv https://greencity.<ip>.sslip.io 2>&1 | grep -E 'issuer|subject'
```

The hostname follows the static IP (`tofu output dev_hostnames`); it changes only if
dev is torn down and recreated, and then has to be updated in
`deploy/cluster/gateway.yaml` and `greencity-chart/values-dev.yaml`.

## First install

The project id `greencity-devsecops` and the dev hostname are already filled in.

```bash
gcloud container clusters get-credentials gc-dev --location europe-central2-a --dns-endpoint --configuration=greencity
helm repo add argo https://argoproj.github.io/argo-helm
helm install argocd argo/argo-cd -n argocd --create-namespace --version 10.18.0 -f deploy/argocd/install/values.yaml
kubectl apply -f deploy/argocd/projects/
kubectl apply -f deploy/argocd/root.yaml
```

Sync waves: add-ons (`-20`) -> `cluster-config` (`-10`) -> applications (`0`).

### Database: the `users` stub

GreenCity shares its database with GreenCityUser, which owns the table `users`. The
Liquibase changeset `update-greencity_user-add_email_field` copies emails from it, so
on an empty Cloud SQL database the app crashes with `relation "users" does not exist`.
Dev runs without GreenCityUser, so once per fresh database apply the same stub as
locally (`local/db-init/01-users-stub.sql`) from a throw-away `psql` pod in the
`default` namespace (Kyverno admits only signed images in `greencity-dev`), with the
password from the `greencity-env` Secret. A shared prod database gets the real table
from GreenCityUser and needs no stub.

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
* `ci.yml` does not run on a push that changes only `values-dev.yaml` or
  `values-prod.yaml`: otherwise merging a promotion PR would build a new digest of the
  same code and open the next promotion PR, without end.
* **Prod:** a PR into `main` that sets the same digest in `values-prod.yaml`; after the
  merge press **Sync** on `greencity-prod`.
* Argo CD Image Updater (digest strategy) is the alternative; it needs a Git write
  credential inside the cluster, which is why the PR-based flow was chosen.

## Admission: only signed images

Two Kyverno policies (`deploy/cluster/kyverno-verify-images.yaml`, both `Deny`) in
namespaces labelled `image-verification=enforced`:

1. `ValidatingPolicy` `greencity-only-our-registry`: every container, init and
   ephemeral container image must come from
   `europe-central2-docker.pkg.dev/<project>/greencity/`;
2. `ImageValidatingPolicy` `greencity-verify-images`: each container image must carry a
   cosign **keyless** signature whose certificate identity is
   `https://github.com/mainocean/GreenCity/.github/workflows/ci.yml@refs/heads/(develop|main)`
   issued by `https://token.actions.githubusercontent.com` (recorded in Rekor);
3. tags are rewritten to the verified digest.

Both use the CEL policy types `policies.kyverno.io/v1`. Kyverno 1.20 (chart 3.10) no
longer executes the legacy `kyverno.io/v1` `ClusterPolicy`, and the chart's install hook
refuses to run while one exists, so on 02.12 Kyverno was not installed at all and
nothing was enforced. The signature check looks only at images that match
`matchImageReferences`, which is why the registry rule is a separate policy.

Kyverno reads signatures from Artifact Registry as
`ns/kyverno/sa/kyverno-admission-controller` through Workload Identity
(`artifactregistry.reader`, `infra/modules/iam`). Binary Authorization is the managed
alternative; Kyverno was chosen because the same policy can be tested locally.

Test the policy (a pod from Docker Hub must be rejected):

```bash
kubectl -n greencity-dev run test --image=nginx:1.27 --restart=Never
```
