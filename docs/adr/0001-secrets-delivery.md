# ADR 0001: How secrets reach the application

* Status: accepted (GC-06, 2026-11-30)
* Context: upstream read secrets with `spring-cloud-azure-starter-keyvault-secrets`,
  authenticated by a long-lived Azure client secret stored in a manually created
  Kubernetes Secret. Azure is out of scope; the target is GKE with Google Secret
  Manager and no long-lived credentials.

## Options

| | External Secrets Operator (`gcpsm`) | Spring Cloud GCP Secret Manager (`sm@`) | Secret Manager add-on (CSI driver) for GKE |
|---|---|---|---|
| App changes | none, plain env vars | new starter, `sm@name` placeholders | read files or sync to env |
| Works for non-Spring workloads (Argo CD, jobs) | yes | no | yes |
| Auth | Workload Identity of the ESO KSA, per-secret IAM | Workload Identity of the app KSA | Workload Identity of the app KSA |
| Rotation | `refreshInterval` + Reloader restart | refresh scope / restart | remount, app must re-read |
| Local development | `.env.local`, no GCP needed | needs GCP or profile switch | not applicable |
| Secret in etcd | yes (Kubernetes Secret) | no | optional |
| Cloud lock-in of the app | none | GCP-specific code | none in code |

## Decision

**External Secrets Operator with a `ClusterSecretStore` for Google Secret Manager,
plus Stakater Reloader** for restarts.

* The application stays cloud-agnostic and identical locally and in GKE.
* One mechanism for every workload in the cluster.
* Least privilege per secret for one identity (the ESO KSA), auditable in IAM.

## Consequences

* Secret values exist as Kubernetes Secrets in etcd. GKE encrypts etcd at rest;
  application-layer secrets encryption with Cloud KMS can be enabled later.
* ESO is a cluster-wide component with Secret Manager access; it runs in its own
  namespace, installed and pinned by Argo CD (GC-07).
* If Kubernetes Secrets in etcd become unacceptable, switch the chart to the Secret
  Manager add-on (CSI) without touching the app.
