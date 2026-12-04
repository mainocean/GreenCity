# CI/CD (GitHub Actions)

| Workflow | Trigger | Jobs (status check names) |
|---|---|---|
| `ci.yml` | PR and push to `develop`/`main` | `maven / verify`, `trivy / fs`, `docker / build`, `publish / artifact-registry` (push only) |
| `secret-scan.yml` (GC-09) | every PR/push; weekly | `gitleaks / diff` (blocking), full-history report |
| `codeql.yml` | PR, push, weekly | `codeql / java-kotlin`, `codeql / actions` |
| `gcp-inventory.yml` (GC-19) | manual, daily | `gcp / inventory` (read-only, [gcp-inventory.md](gcp-inventory.md)) |
| `lint-workflows.yml` | changes in `.github/` | `lint / actionlint`, `lint / zizmor` |
| `.github/dependabot.yml` | weekly | Maven, Actions, Docker, OpenTofu, Helm into `develop` |

Required checks for the rulesets (GC-02): `gitleaks / diff`, `maven / verify`,
`trivy / fs`, `docker / build`.

## Security baseline

* `permissions: {}` at the top of every workflow; each job asks only for what it needs.
  `id-token: write` exists only in `publish / artifact-registry`, `infra / plan` and
  `gcp / inventory`.
* Every action is pinned to a full commit SHA with a `# vX.Y.Z` comment; versions
  younger than two weeks are not adopted (Dependabot `cooldown: 14`).
* `step-security/harden-runner` is the first step (egress **audit** for now; switch to
  `block` with an allowlist once a few runs show the real endpoints).
* `actions/checkout` always with `persist-credentials: false`.
* Trivy and actionlint binaries are downloaded from their GitHub releases and checked
  against a pinned SHA-256 (no third-party scanning actions).
* The GitHub Packages token reaches Docker only as a BuildKit secret (`gh_token`),
  never as a build arg.
* Untrusted values reach shell scripts only through `env:`.
* CI uses the runner's Maven 3.9.x. The inherited wrapper pinned Maven 3.6.0, too old
  for Java 21; `.mvn/wrapper/maven-wrapper.properties` now points to 3.9.15.
* No cloud keys anywhere: GitHub authenticates to GCP with Workload Identity
  Federation (`google-github-actions/auth` with `workload_identity_provider`, never
  `credentials_json`).

## Scanning gates

| Scanner | What | Fails the build on |
|---|---|---|
| Maven `verify` | unit tests, checkstyle, JaCoCo | any failure |
| Trivy `fs` | dependencies (`--offline-scan`: POMs only from the restored `~/.m2`, no Maven Central calls), IaC/Helm/Dockerfile misconfig, secrets | CRITICAL (fixable); HIGH is shown in the job summary only |
| Trivy `image` | OS and Java packages in the runtime image, secrets in layers | CRITICAL (fixable) |
| Gitleaks | secrets in new commits | any finding |
| CodeQL | Java and Actions SAST | alerts in the Security tab (not blocking yet) |

All SARIF reports land in **Security -> Code scanning**.

## Publishing (push to `develop`/`main` only)

1. Workload Identity Federation token for this repository and ref
   (the pool trusts `mainocean/GreenCity` and, since GC-21, `mainocean/GreenCityUser`,
   owner id `110060521`. Writing to Artifact Registry is bound to repository@ref pairs:
   `mainocean/GreenCity@refs/heads/develop`, `mainocean/GreenCity@refs/heads/main`
   and `mainocean/GreenCityUser@refs/heads/dev`, which pushes the image `user`).
2. `gcloud auth configure-docker <region>-docker.pkg.dev`.
3. Build and push `<region>-docker.pkg.dev/<project>/<repo>/app:<git-sha>` with a
   BuildKit SBOM and `provenance: mode=max`. Tags are immutable; everything downstream
   uses the **digest**.
4. `cosign sign` (keyless, GitHub OIDC -> Sigstore) and `cosign attest` with a
   CycloneDX SBOM, both by digest.
5. The `image-ref` artifact (`image@sha256:...`) is consumed by the promotion workflow
   (GC-07).

Verify a published image yourself:

```bash
cosign verify <region>-docker.pkg.dev/<project>/greencity/app@sha256:<digest> \
  --certificate-identity-regexp '^https://github\.com/mainocean/GreenCity/\.github/workflows/ci\.yml@refs/heads/(develop|main)$' \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com
cosign verify-attestation --type cyclonedx <same image@digest> \
  --certificate-identity-regexp '<same>' --certificate-oidc-issuer https://token.actions.githubusercontent.com
```

The job is skipped while `GCP_WIF_PROVIDER` is empty, so CI stays green before the
infrastructure exists.

## Variables and secrets

Variables are identifiers, not secrets. Set them yourself; never paste a secret into a
chat or an issue.

| Name | Kind | Example / source |
|---|---|---|
| `GCP_PROJECT_ID` | variable | `tofu output -raw project_id` |
| `GCP_REGION` | variable | `europe-central2` |
| `GCP_WIF_PROVIDER` | variable | `tofu output -raw github_wif_provider` (full resource name `projects/<number>/locations/global/workloadIdentityPools/github/providers/github`) |
| `GAR_REPOSITORY` | variable | `greencity` |
| `GCP_INVENTORY_WIF_PROVIDER`, `GCP_INVENTORY_SA` | variable | `infra/bootstrap` outputs `inventory_wif_provider`, `inventory_service_account` (GC-19) |
| `GCP_INVENTORY_COSTS` | variable, optional | `false` leaves costs out of the public inventory report |
| `SONAR_ORGANIZATION`, `SONAR_PROJECT_KEY` | variable, optional | your SonarCloud org/project |
| `SONAR_TOKEN` | secret, optional | SonarCloud token; without it Sonar is skipped |
| `GH_PACKAGES_TOKEN` | secret, optional | fine-grained PAT with **Packages: read** only, needed if the job token cannot read `ldm-spring-boot-starter` |

```bash
gh variable set GCP_REGION -b europe-central2
gh variable set GAR_REPOSITORY -b greencity
gh variable set GCP_PROJECT_ID -b <project-id>
gh variable set GCP_WIF_PROVIDER -b <provider-resource-name>
gh secret set SONAR_TOKEN
gh secret set GH_PACKAGES_TOKEN
```

`gh secret set` without `-b` prompts for the value, so it never lands in shell history.

## Local equivalents

```bash
mvn -B -s .mvn/ci-settings.xml verify        # Maven 3.9+, needs GITHUB_ACTOR/GITHUB_TOKEN
DOCKER_BUILDKIT=1 docker build --secret id=gh_token,env=GITHUB_TOKEN -t greencity:local .
trivy fs --scanners vuln,misconfig,secret --skip-dirs legacy .
trivy image greencity:local
actionlint && zizmor .github/
```
