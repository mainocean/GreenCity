# greencity Helm chart

Deploys the GreenCity backend to **GKE** (Autopilot or Standard). Rewritten in GC-04:
the 0.x chart (Docker Hub `:latest`, Azure Key Vault credentials, ingress-nginx) is gone.

## What the chart creates

| Resource | Why |
|---|---|
| `Deployment` | Non-root (UID/GID 10001), read-only root FS, `drop: [ALL]`, `seccompProfile: RuntimeDefault`, `emptyDir` for `/tmp` and `/app/logs`, explicit requests = limits (Autopilot bills by requests) |
| `ServiceAccount` | Dedicated KSA; optional `iam.gke.io/gcp-service-account` annotation for Workload Identity (GCS backups, GC-06). Token not mounted |
| `ConfigMap` | Non-secret settings from `.Values.config` (secret-looking keys are rejected by the schema) |
| `ExternalSecret` | External Secrets Operator reads Google Secret Manager and creates `<fullname>-env` |
| `Service` | Only the app port (80 -> `containerPort`, 8080). Actuator stays on the management port 8081, which no Service exposes |
| `Gateway`, `HTTPRoute` | GKE Gateway API, class `gke-l7-global-external-managed`, Google-managed certificate via a Certificate Manager map |
| `HealthCheckPolicy`, `GCPBackendPolicy` | LB health check on `/actuator/health/readiness:8081`; LB logging; optional Cloud Armor policy |
| `NetworkPolicy` | In: Google Front End / health-check ranges, Prometheus namespace. Out: DNS, metadata server, Cloud SQL private range, 443 and SMTP to public addresses only |
| `PodDisruptionBudget` | When `replicaCount > 1` or HPA is on |
| `HorizontalPodAutoscaler` | Optional |
| `Ingress` | Fallback for non-GKE clusters, off by default |

Probes: `startupProbe` and `livenessProbe` on `/actuator/health/liveness`,
`readinessProbe` on `/actuator/health/readiness`, all on the management port (the app
enables `management.endpoint.health.probes.enabled`, GC-08).

## Image

Set **either** `image.digest` (preferred, written by the promotion PR from CI) **or**
`image.tag` (a git SHA). The digest wins. `latest` fails the render.

## Secrets

No secret values live in values files. `externalSecret.data` maps Secret Manager keys
(kebab-case, optionally prefixed per environment with `remoteKeyPrefix`, e.g.
`gc-dev-`) to env vars (UPPER_SNAKE). The `ClusterSecretStore` (`gcp-secret-manager`)
is installed by Argo CD (GC-07) and authenticates with Workload Identity. Stakater
Reloader restarts the pods when the Secret changes. Full mapping: `docs/secrets.md`.

## Namespace

The target namespace must carry `pod-security.kubernetes.io/enforce: restricted`.
Argo CD sets it through `managedNamespaceMetadata` (GC-07). For a manual install:

```bash
kubectl create namespace greencity
kubectl label namespace greencity pod-security.kubernetes.io/enforce=restricted
```

## Usage

```bash
helm lint --strict greencity-chart -f greencity-chart/ci/lint-values.yaml
helm template gc greencity-chart -n greencity-dev \
  -f greencity-chart/values-dev.yaml --set image.digest=sha256:<digest>
```

Environment files: `values-dev.yaml` (auto-sync), `values-prod.yaml` (manual sync,
2 replicas, Cloud Armor, no localhost in CORS).

GreenCityUser (GC-21) is a second release of the same chart:
`values-user-dev.yaml` sets `nameOverride: greencity-user`, `containerPort: 8060`,
its own database secrets (`user-datasource-*`) and the `https-user` listener of the
shared Gateway. Argo CD app: `deploy/argocd/apps/greencity-user-dev.yaml`. The project id is
`greencity-devsecops`; replace the `example.com` hostnames with the real ones.

## Checks (CI job `helm / lint` and pre-commit)

```bash
helm lint --strict greencity-chart -f greencity-chart/ci/lint-values.yaml
helm template gc greencity-chart -f greencity-chart/values-prod.yaml \
  -f greencity-chart/ci/lint-values.yaml | kubeconform -strict -summary \
  -schema-location default \
  -schema-location 'https://raw.githubusercontent.com/datreeio/CRDs-catalog/main/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json'
trivy config --ignorefile .trivyignore.yaml greencity-chart \
  --helm-values greencity-chart/values-prod.yaml --helm-values greencity-chart/ci/lint-values.yaml
```
