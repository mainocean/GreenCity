# Legacy CI/CD from upstream (reference only)

These files came from `ita-social-projects/GreenCity` and are **not executed** in this
fork. They were moved here in GC-03 instead of being deleted, as a record of how
upstream built and deployed the app. The active pipeline lives in `.github/workflows/`
(see `docs/ci.md`).

| File | What it did upstream | Why it is retired here |
|---|---|---|
| `github-main.yml` (was `.github/workflows/main.yml`) | On push/PR to `dev`: `mvn install sonar:sonar` with the upstream SonarCloud org, Docker build, push to Docker Hub `skyere/greencity`, then deploy the **whole repository** to `gh-pages`. | No `permissions:`, actions v1/v2 by tag, pushes to someone else's registry, publishes the repo (and leaked keys) to Pages, Docker build without the `gh_token` secret. |
| `az-cd-pipeline.yml` | Azure DevOps, dev: reads `LOGGING-ITA-TOKEN` from Azure Key Vault, writes it into `settings.xml` with `echo`, `mvn package`, Docker build/push, then `HelmDeploy` of `greencity-chart` into Kubernetes. | Azure is out of scope; token written to a file in the workspace. Replaced by GitHub Actions + Artifact Registry + Argo CD. |
| `az-cd-pipeline-prod.yml` | Same flow for the prod environment. | Same as above. |
| `Jenkinsfile` | Minimal Jenkins pipeline: `mvn package`, `mvn test`. | No deploy, no security checks; superseded by GitHub Actions. |
| `old_travis.yml` | Travis CI: `mvn install sonar:sonar` with JaCoCo. | Travis is no longer used. |
| `Procfile` | Heroku process definition (`java -jar target/greencity-0.0.1-SNAPSHOT.jar`). | Heroku is not used; the jar path is outdated. |
| `chart-test/` (**removed in GC-16**) | Go/Terratest test that installed the Helm chart into a cluster and checked the Service/Ingress, using the `skyere` image. | Tied to the old chart and Docker Hub image; replaced by `helm lint`, `helm template | kubeconform` and `trivy config` in CI (GC-04). Deleted because its `go.mod` pinned old `golang.org/x/crypto` and `golang.org/x/net` and raised 14 Dependabot alerts (7 critical) for code nothing runs. Still in git history: `git log -- legacy/ci/chart-test`. |

Upstream deploy flow, for reference: **Azure DevOps -> Maven -> Docker Hub -> Helm ->
Kubernetes**, secrets from Azure Key Vault. The new flow is **GitHub Actions ->
Artifact Registry (signed image) -> Argo CD -> GKE**, secrets from Google Secret Manager
via External Secrets Operator.
