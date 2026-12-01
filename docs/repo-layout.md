# Repository layout

What each top-level folder and file is for. Upstream code (the Spring Boot app)
is kept as it was; everything DevSecOps lives in `.github/`, `deploy/`,
`greencity-chart/`, `infra/`, `scripts/` and `docs/`.

## Application (upstream, Maven multi-module)

| Path | What it holds |
|---|---|
| `pom.xml` | Parent POM: Java 21, Spring Boot 3.5, module list, plugin versions. |
| `core/` | The runnable Spring Boot app (`GreenCityApplication`): REST and web controllers, security config, exporters, `application*.properties`, Thymeleaf templates, i18n messages. The Docker image is built from this module. |
| `service-api/` | Contracts shared by the other modules: service interfaces, DTOs, enums, validators, exceptions, Feign clients. No implementations. |
| `service/` | Business logic: service implementations, mappers, schedulers, achievements and rating, notifications. |
| `dao/` | Persistence: JPA entities, Spring Data repositories, Liquibase changelogs in `src/main/resources/db/`. |
| `mvnw`, `mvnw.cmd`, `.mvn/` | Maven wrapper. `.mvn/ci-settings.xml` is the Maven settings file used by CI (Google's mirror of Maven Central). |
| `checkstyle.xml`, `formatter.xml`, `lombok.config`, `.editorconfig` | Code style. Checkstyle runs in `mvn verify`. |

## Container and local run

| Path | What it holds |
|---|---|
| `Dockerfile` | Multi-stage build: Maven 3.9 / JDK 21 build stage, then a JRE 21 runtime running only the `core` jar as UID 10001. |
| `.dockerignore` | Keeps `.git`, `.env*`, `target/` and IDE files out of the build context. |
| `compose.local.yml` | Local stack: PostgreSQL 16 + the app, reading `.env.local`. |
| `local/db-init/` | SQL run once by the local Postgres container (stub `users` table that GreenCityUser owns in the shared database). |
| `.env.local` | Local values for the app's env vars. Git-ignored, never committed. |

## CI and repository settings (`.github/`)

| Path | What it holds |
|---|---|
| `workflows/ci.yml` | PR and push pipeline: `maven / verify`, `trivy / fs`, `docker / build` (with a Trivy image scan that fails on fixable CRITICAL). On push to `develop`/`main`, `publish / artifact-registry` pushes the image through WIF, signs it with cosign and attaches an SBOM. |
| `workflows/promote-dev.yml` | After a green `ci` run on `develop`, opens a PR that pins the new image digest in `greencity-chart/values-dev.yaml`. Skips until publishing is configured. |
| `workflows/codeql.yml` | CodeQL SAST for Java and Actions. |
| `workflows/secret-scan.yml` | `gitleaks / diff` fails a PR or push that adds a secret; a scheduled full-history scan only reports (upstream history has known leaks). |
| `workflows/helm.yml` | Lints the Helm chart, validates the rendered manifests with kubeconform and scans them. |
| `workflows/infra.yml` | `tofu fmt/validate`, tflint and Trivy config on `infra/`; read-only `tofu plan` on PRs. |
| `workflows/gitops.yml` | Validates the Argo CD and cluster manifests in `deploy/` with kubeconform. |
| `workflows/gcp-inventory.yml` | Read-only inventory of the GCP project (resources, budgets, costs) via WIF as `gc-inventory`; manual or daily, `develop` only (GC-19, `docs/gcp-inventory.md`). |
| `workflows/lint-workflows.yml` | actionlint and zizmor on the workflows themselves. |
| `actions/install-trivy/` | Composite action that installs a pinned, checksum-verified Trivy. |
| `rulesets/` | Branch protection as code for `develop` and `main`, applied by `scripts/git/apply-rulesets.sh`. |
| `dependabot.yml` | Update PRs for Maven, GitHub Actions, Docker, Terraform providers and Helm. |
| `CODEOWNERS`, `pull_request_template.md`, `ISSUE_TEMPLATE/` | Review routing and PR/issue templates. |

## Kubernetes

| Path | What it holds |
|---|---|
| `greencity-chart/` | Helm chart for the app: Deployment, Service, Gateway/HTTPRoute, ExternalSecret, ServiceAccount (Workload Identity annotation), NetworkPolicy, PDB, HPA. `values.yaml` holds safe defaults, `values-dev.yaml`/`values-prod.yaml` the per-environment settings and the pinned image digest; `values.schema.json` rejects bad values; `ci/` has lint-only values. |
| `deploy/argocd/` | GitOps entry point. `root.yaml` is the app-of-apps; `apps/` lists every Argo CD Application (GreenCity dev/prod, External Secrets, Kyverno, Reloader, cluster config); `projects/` restricts what they may deploy; `install/values.yaml` configures Argo CD itself. |
| `deploy/cluster/` | Cluster-wide objects synced by Argo CD: the `ClusterSecretStore` pointing at Secret Manager and the Kyverno policy that admits only images signed by this repo's CI. |

## Cloud infrastructure (`infra/`, OpenTofu)

| Path | What it holds |
|---|---|
| `bootstrap/` | Run once by the owner: required APIs, the GCS state bucket, the Cloud KMS key that encrypts state, org policies, the billing budget alert, and the read-only inventory identity plus the billing export dataset (`inventory.tf`, GC-19). |
| `envs/dev/` | The dev environment: wires the modules together with dev values. `tofu plan/apply` runs here. |
| `modules/network` | VPC, subnet, Cloud NAT, private services access for Cloud SQL. |
| `modules/gke` | Zonal GKE Standard cluster and node pool, Workload Identity enabled. |
| `modules/cloudsql` | PostgreSQL 16, private IP only, SSL, backups and PITR, the app user. |
| `modules/artifact_registry` | Docker repository with immutable tags and cleanup policies. |
| `modules/secrets` | Secret Manager secrets `gc-<env>-*` (containers, plus values Tofu knows such as the DB URL and password). |
| `modules/iam` | Identities: GitHub WIF pool, read-only plan SA, ESO and Kyverno access, the app service account. |
| `modules/storage` | GCS bucket for app database dumps. |
| `modules/apikeys`, `modules/certificate` | Google Maps API keys with restrictions; Certificate Manager (prod, optional). |

## Scripts, docs, the rest

| Path | What it holds |
|---|---|
| `scripts/git/` | `apply-rulesets.sh`, `repo-settings.sh`, `delete-remote-branches.sh`: GitHub settings as reviewable scripts, dry run by default. |
| `scripts/git-hooks/` | Local pre-commit hook. |
| `scripts/gcp-inventory.sh` | Read-only project inventory as Markdown; used by `gcp-inventory.yml`, also runs locally. |
| `scripts/ci/` | Helpers called from workflows (`tflint-changed.sh`). |
| `.pre-commit-config.yaml`, `.gitleaks.toml` | pre-commit hooks (gitleaks, private keys, hadolint, actionlint, zizmor, tofu fmt, tflint, helm lint, file hygiene) and the gitleaks config. |
| `.trivyignore.yaml` | Accepted Trivy findings, each with a reason and an expiry date. |
| `.coderabbit.yaml` | Settings for the AI review bot on PRs. |
| `docs/` | Project docs: `git-flow.md`, `ci.md`, `infra.md`, `secrets.md`, `gitops.md`, `gcp-inventory.md`, `adr/` (decisions), `security/` (leak prevention). |
| `docs-photos/` | Screenshots used by the upstream README. |
| `legacy/ci/` | Old Travis, Jenkins and Azure pipelines kept for reference; nothing runs them. |
| `SECURITY.md` | How to report a vulnerability. |

## Where secrets live

No secret value is stored in this repository or in GitHub.

```
Google Secret Manager, project greencity-devsecops, secrets gc-dev-*
  values: DB ones written by OpenTofu (infra/modules/secrets),
          the rest added by the owner with gcloud
        |
        |  External Secrets Operator, namespace external-secrets
        |  (installed by deploy/argocd/apps/external-secrets.yaml)
        |  authenticates with Workload Identity: its Kubernetes
        |  service account is granted secretAccessor on each secret
        |  (infra/modules/iam), no key file
        v
ClusterSecretStore gcp-secret-manager   (deploy/cluster/)
        v
ExternalSecret greencity                (greencity-chart/templates/)
        v
Kubernetes Secret greencity-env, namespace greencity-dev
        v
envFrom in the Deployment -> Spring placeholders
```

Workload Identity is how pods prove who they are to Google, not a place where
secrets are kept. It is set up in `infra/modules/gke` (cluster workload pool)
and `infra/modules/iam` (who may do what). Locally the same variables come from
`.env.local`. Details, naming and rotation: [`secrets.md`](secrets.md).
