# Infrastructure (OpenTofu, Google Cloud)

Everything in `infra/` is applied **only from the owner's machine**, after reading the
plan. CI runs static checks and (once set up) a read-only plan as a PR comment.

```mermaid
flowchart LR
  subgraph GH[GitHub]
    A[Actions: ci.yml] -- OIDC --> WIF
    P[Actions: infra.yml plan] -- OIDC --> WIF
  end
  WIF[Workload Identity Pool 'github'<br/>mainocean/GreenCity, GreenCityUser] -->|repo@branch: artifactregistry.writer| AR[(Artifact Registry<br/>greencity, immutable tags)]
  WIF -->|impersonate| PLAN[gc-tofu-plan SA<br/>viewer + state read + KMS]
  subgraph VPC[VPC gc-dev, europe-central2]
    GKE[GKE Standard, zonal<br/>2 x e2-standard-2 Spot, private nodes,<br/>DNS endpoint, Dataplane V2, Gateway API]
    SQL[(Cloud SQL PG16<br/>private IP, SSL only,<br/>backups + PITR)]
    NAT[Cloud NAT<br/>static IP]
  end
  GKE -- private IP 5432 --> SQL
  GKE -- egress --> NAT --> MAPS[Google Maps APIs<br/>backend key IP-restricted]
  GKE -- ESO via Workload Identity --> SM[(Secret Manager<br/>gc-dev-*)]
  GKE -- app GSA gc-app --> GCS[(GCS gc-dev-db-backups<br/>30-day lifecycle)]
  GKE -- user GSA gc-user --> UF[(GCS gc-dev-user-files<br/>public read, tag public-assets)]
  AR --> GKE
  LB[Global external ALB<br/>one shared Gateway, static IP<br/>TLS: cert-manager + Let's Encrypt] --> GKE
  STATE[(GCS tofu state<br/>versioned)] --- KMS[Cloud KMS key<br/>state encryption]
```

## Layout

| Path | What |
|---|---|
| `infra/bootstrap/` | Project-wide, run once: APIs, KMS key ring + key for state encryption, state bucket, org policies (if an organization exists), budget, read-only inventory identity + `billing_export` dataset (GC-19, [gcp-inventory.md](gcp-inventory.md)) |
| `infra/modules/network` | Custom VPC, GKE subnet with secondary ranges, Private Google Access, Cloud Router + Cloud NAT with a reserved IP, explicit deny-all ingress, LB health-check allow, VPC Flow Logs (20% sampling), Private Service Access range |
| `infra/modules/gke` | Standard zonal (default: one regular `e2-standard-2` node in `europe-central2-a`) or Autopilot; private nodes, DNS-based control-plane endpoint (IP endpoint off), `REGULAR` channel, Gateway API, Security Posture basic, dedicated node SA, weekend maintenance window |
| `infra/modules/artifact_registry` | Docker repo `greencity`, immutable tags, delete untagged after 14 days, keep last 20 |
| `infra/modules/cloudsql` | PostgreSQL 16, Enterprise, `db-f1-micro`, private IP only, `ENCRYPTED_ONLY`, automated backups + PITR (7 days), deletion protection, `cloudsql.iam_authentication=on`, connection/lock/temp-file logging |
| `infra/modules/storage` | Backup bucket: uniform access, public access prevention, versioning, delete after 30 days |
| `infra/modules/user_files` | GC-21: bucket for user images written by GreenCityUser. Tagged `public-assets=true`, `allUsers` get `roles/storage.legacyObjectReader` (read an object by link, no listing), no lifecycle deletion |
| `infra/modules/secrets` | Secret Manager containers `gc-dev-*`, user-managed replication in the region |
| `infra/modules/iam` | (a) GitHub WIF pool/provider (GreenCity and GreenCityUser; Artifact Registry write per repository@branch), (b) read-only plan SA, (c) ESO secret access and Kyverno registry read (GC-07), (d) app GSA, (e) GreenCityUser GSA `gc-user` (Workload Identity for `greencity-user`, `roles/storage.objectUser` on the user files bucket) |
| `infra/modules/apikeys` | Optional: the two Google Maps keys with restrictions in code |
| `infra/modules/certificate` | Optional, only for an own domain: Google-managed certificate and certificate map |
| `infra/envs/dev` | Composes the modules for dev and reserves the global static IP of the shared Gateway (output `dev_hostnames`: `greencity.<ip>.sslip.io`, `argocd.<ip>.sslip.io`). `prod` is a copy with `manage_shared = false` |

## Files

Every OpenTofu root (`bootstrap`, `envs/dev`) uses the same split: `versions.tf`
pins tools and configures state, `variables.tf` declares inputs, `main.tf` holds
the resources, `outputs.tf` exposes values for other steps.

| File | In git | Purpose |
|---|---|---|
| `infra/.gitignore` | yes | Keeps local state, plans, `*.tfvars` and `*_override.tf` out of git |
| `infra/.tflint.hcl` | yes | TFLint config for CI: recommended Terraform rules + Google ruleset 0.40.0 |
| `infra/bootstrap/.gitignore` | yes | Extra ignores for the phase-1 helpers (`local_override.tf`, `terraform.tfvars`) |
| `infra/bootstrap/versions.tf` | yes | OpenTofu and provider versions, client-side state/plan encryption with the KMS key, `google` provider with default labels |
| `infra/bootstrap/backend.tf` | yes | Remote state in `gs://<project>-tofu-state`, prefix `bootstrap` |
| `infra/bootstrap/variables.tf` | yes | Inputs: project, region, prefix, admin member, org id, billing account, budget, GitHub repository/owner id, billing account for the inventory |
| `infra/bootstrap/main.tf` | yes | APIs, KMS key ring and key (adopted with `import` blocks), state bucket, org policies, optional budget |
| `infra/bootstrap/inventory.tf` | yes | GC-19: separate WIF pool `github-readonly` for one workflow on `develop`, read-only inventory SA with narrow viewer roles, `billing_export` BigQuery dataset ([gcp-inventory.md](gcp-inventory.md)) |
| `infra/bootstrap/outputs.tf` | yes | Project number, state bucket name, KMS key id, inventory WIF provider and SA |
| `infra/bootstrap/terraform.tfvars.example` | yes | Template for `terraform.tfvars` |
| `infra/bootstrap/.terraform.lock.hcl` | yes | Provider checksums, so every machine and CI get the same provider build |
| `infra/bootstrap/terraform.tfvars` | no | Real values for this project (copied from the example) |
| `infra/bootstrap/.terraform/` | no | Downloaded providers and backend metadata, recreated by `tofu init` |
| `infra/envs/dev/versions.tf` | yes | Same as bootstrap, plus the backend: state prefix `envs/dev` in the same bucket |
| `infra/envs/dev/variables.tf` | yes | Inputs for dev: zone, GKE mode, deletion protection, SQL tier, DB password version, own domain, Maps keys |
| `infra/envs/dev/main.tf` | yes | Wires the modules together for dev, lists the Secret Manager secret names, reserves the Gateway static IP |
| `infra/envs/dev/outputs.tf` | yes | Values for GitHub variables, `kubectl`, the Helm chart and Argo CD (WIF provider, registry URL, cluster, IPs, hostnames) |
| `infra/envs/dev/terraform.tfvars.example` | yes | Template for `terraform.tfvars` |
| `infra/envs/dev/.terraform.lock.hcl` | yes | Provider checksums for dev (`google`, `random`) |
| `infra/modules/<name>/main.tf` | yes | One file per module: variables, resources and outputs together (see the table above) |

`infra/bootstrap/.terraform/terraform.tfstate` is **not** the infrastructure state,
despite the name. It only records which backend `tofu init` configured (`gcs`,
prefix `bootstrap`) and holds no resources. The real state is
`gs://greencity-devsecops-tofu-state/bootstrap/default.tfstate`, KMS-encrypted.

Versions: OpenTofu >= 1.11 (CI pins 1.13.9), `hashicorp/google` 8.10.0,
`hashicorp/random` 3.9.1; `.terraform.lock.hcl` is committed for linux_amd64,
darwin_arm64 and darwin_amd64.

## Secrets never in state

* **DB password**: generated by `ephemeral "random_password"` and sent only through the
  write-only attributes `google_sql_user.password_wo` and
  `google_secret_manager_secret_version.secret_data_wo`. It is not stored in the state
  or the plan. Rotate with `db_password_version = 2`, apply, and ESO + Reloader pick
  it up.
* **Maps keys** (optional module): `key_string` is a computed attribute, so it **is**
  in the state. The state is encrypted client-side with the KMS key (and the bucket is
  private), which is why this is acceptable; if you prefer, create the keys by hand and
  add them as Secret Manager versions instead.
* All other secret values (JWT key, mail password, OpenAI key, service URLs) are
  added by hand as new secret versions, never through Tofu:
  `printf '%s' "$VALUE" | gcloud secrets versions add gc-dev-jwt-secret-key --data-file=-`.

## Bootstrap (once)

Chicken-and-egg: the state should be encrypted with a KMS key and stored in a bucket,
but both are created by Tofu. Resolution: create **only the KMS key** with gcloud,
let Tofu adopt it with `import` blocks, keep the very first state local (but already
KMS-encrypted), then migrate it into the bucket.

All commands use the dedicated `greencity` gcloud configuration, so the `default`
configuration (other projects, the Second Brain egress monitor) stays active and the
global Application Default Credentials file is never overwritten. OpenTofu gets a
short-lived token from that configuration instead of ADC:

```bash
gcloud config configurations create greencity
gcloud auth login --configuration=greencity
gcloud config set project greencity-devsecops --configuration=greencity
gcloud config configurations activate default
export GOOGLE_OAUTH_ACCESS_TOKEN="$(gcloud auth print-access-token --configuration=greencity)"   # valid ~1 h
```

Create the KMS key (once):

```bash
gcloud services enable cloudkms.googleapis.com --configuration=greencity
gcloud kms keyrings create gc-tofu --location europe-central2 --configuration=greencity
gcloud kms keys create tofu-state --keyring gc-tofu --location europe-central2 --purpose encryption --rotation-period 90d --next-rotation-time +P90D --configuration=greencity
```

Phase 1, local state (the override file is git-ignored):

```bash
cd infra/bootstrap
cp terraform.tfvars.example terraform.tfvars      # fill in
printf 'terraform {\n  backend "local" {}\n}\n' > local_override.tf
tofu init
tofu plan -out=tfplan                               # read it
tofu apply tfplan
```

Phase 2, move the state into the bucket it just created:

```bash
rm local_override.tf
tofu init -migrate-state
rm -f terraform.tfstate terraform.tfstate.backup
```

Then the environment:

```bash
cd ../envs/dev
cp terraform.tfvars.example terraform.tfvars
tofu init
tofu plan -out=tfplan
tofu apply tfplan
```

Afterwards set the GitHub variables from the outputs (`docs/ci.md`):
`github_wif_provider` -> `GCP_WIF_PROVIDER`, `tofu_plan_service_account` ->
`GCP_TOFU_PLAN_SA`, plus `GCP_PROJECT_ID`, `GCP_REGION`, `GAR_REPOSITORY=greencity`.

Why not a pbkdf2 passphrase for the first run: it works (tested locally with an offline config), but it adds
a second secret to keep and a migration step from passphrase to KMS. Creating the key
with gcloud first means the state is KMS-encrypted from its very first byte.

## Organization policies

The project is in the organization `mainoceanm-demo-devops-org` (created by Google at
sign-up), so set `org_id` and the policies apply. `org_id` set: bootstrap enforces `iam.disableServiceAccountKeyCreation`,
`iam.disableServiceAccountKeyUpload`, `storage.publicAccessPrevention`,
`sql.restrictPublicIp`, `compute.requireOsLogin` on the project.

`storage.publicAccessPrevention` has one exception (GC-21): buckets tagged
`public-assets=true` may be public-read. The tag key is created by bootstrap in the
project itself, so only project owners can attach it, and only
`gc-dev-user-files` (user images that browsers load by permanent links) carries
it. Every other bucket, an untagged new one included, stays enforced. Check:

```bash
gcloud org-policies describe storage.publicAccessPrevention --project=greencity-devsecops --configuration=greencity
gcloud resource-manager tags bindings list --parent=//storage.googleapis.com/projects/_/buckets/gc-dev-user-files --location=europe-central2 --configuration=greencity
```

**No organization** (not the case here, kept for other setups): org policies
cannot be set on a project without an organization. Equivalent manual practice:

* never create SA keys (nothing in this repo needs one; CI and pods use Workload
  Identity) and check monthly: `gcloud iam service-accounts keys list --iam-account <sa> --managed-by user`;
* every bucket is created by Tofu with `public_access_prevention = "enforced"`;
* Cloud SQL has `ipv4_enabled = false`;
* no VMs outside GKE.

## Cost guardrails

Budget: `greencity-10usd` already exists (created by hand on 28.11: $10/month,
50/90/100% of actual spend, **all credits excluded** so it alerts during the trial).
The bootstrap module can manage it instead (`billing_account` + `tofu import`); it uses
the same credit treatment. Rough monthly cost of dev, list prices, before credits:

| Item | ~USD/month |
|---|---|
| GKE zonal cluster fee | 0 (free tier covers one zonal cluster) |
| 2 nodes `e2-standard-2` **Spot**, + 30 GB `pd-balanced` each | 45-55 |
| Cloud SQL `db-f1-micro` + 10 GB SSD | 10-12 |
| Cloud NAT gateway + static IP | 3-5 |
| Global LB: one forwarding rule for the shared Gateway + its static IP | ~20 |
| Artifact Registry, GCS, Secret Manager, KMS | < 2 |

Total about $85-95/month with the nodes running 24/7; set the budget to about $100.
Spot nodes since 03.12: Google may reclaim one at any time, the app then restarts on
the other node or on the replacement within minutes; fine for dev, not for prod.
At night and on long breaks dev sleeps (GC-20): node pool 0, Cloud SQL stopped.
Nothing is deleted: the database, the secrets, the certificate and the static IP
(so the same `*.sslip.io` address) stay; the LB rule, IPs, NAT and the SQL disk
keep costing ~$1/day.

```bash
scripts/dev-pause.sh      # node pool -> 0, Cloud SQL -> NEVER; ~1-2 min
scripts/dev-resume.sh     # Cloud SQL -> ALWAYS, node pool -> 2, waits for Argo CD,
                          # prints the URLs and the HTTP status; ~10-15 min
```

Both switches are outside Tofu: the node pool ignores `node_count` and Cloud SQL
ignores `activation_policy` (`lifecycle.ignore_changes`), so `tofu plan` on a
paused stand shows no changes and an `apply` does not wake it up. `node_count`
still sets the pool size when the pool is created; to change it later, pass the
number to `dev-resume.sh` (for example `scripts/dev-resume.sh 3`).

Why two nodes (02.12): one `e2-standard-2`
has ~1930m allocatable CPU; GKE system pods (Dataplane V2, DNS, logging, metadata
server) take ~800m, Argo CD and the add-ons ~900m, and the app requests 500m, so a
single node leaves the app `Pending` with `Insufficient cpu`. Cheapest option for long
breaks: `scripts/dev-down.sh` (destroys everything except the state bucket and KMS key).

Known accepted findings (`trivy config`): buckets use Google-managed encryption, not
CMEK (LOW); backup bucket has no access logging (MEDIUM). Both are cost/complexity
trade-offs for a course environment.

## Bring dev up and tear it down

`scripts/dev-up.sh` runs `tofu plan`, asks before `apply`, fetches cluster
credentials and installs Argo CD, which then deploys everything else from git.

`scripts/dev-down.sh` tears it down in the right order. First it stops Argo CD and
deletes the Gateways, so GKE removes the load balancer it created itself (Tofu
does not know about it, and a leftover one blocks deleting the VPC). Then it lifts
deletion protection and runs `tofu destroy`. `tofu destroy` also deletes the Secret
Manager secrets, so values added by hand (JWT key, mail, OpenAI) have to be added
again after the next `dev-up.sh`.

By hand:

```bash
cd infra/envs/dev
tofu apply -var deletion_protection=false     # lifts GKE / Cloud SQL protection
tofu destroy
```

The state bucket and the KMS key (`prevent_destroy`) stay; delete the whole project
when the course is over.
