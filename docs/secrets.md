# Secrets (GC-06)

## Flow

```
Google Secret Manager (gc-<env>-<name>)
  -> External Secrets Operator (ClusterSecretStore "gcp-secret-manager",
     provider gcpsm, Workload Identity, no keys)
  -> Kubernetes Secret greencity-env (namespace greencity-<env>)
  -> envFrom in the Deployment (UPPER_SNAKE env vars)
  -> Spring placeholders in application.properties
```

The application has no cloud SDK for secrets: Azure Key Vault starter, its BOM and
`AZURE_CLIENT_ID/SECRET_ID/TENANT_ID` were removed. Locally the same variables come
from `.env.local` (git-ignored).

## Naming

`<prefix>-<env>-<kebab-name>` in Secret Manager, `UPPER_SNAKE` in the pod.
The chart strips the prefix with `externalSecret.remoteKeyPrefix` (`gc-dev-`).

| Secret Manager (`gc-dev-` + ...) | Env var | Written by | Notes |
|---|---|---|---|
| `datasource-url` | `DATASOURCE_URL` | OpenTofu (`cloudsql`) | `jdbc:postgresql://<private-ip>:5432/greencity?sslmode=require` |
| `datasource-username` | `DATASOURCE_USERNAME` | OpenTofu | |
| `datasource-password` | `DATASOURCE_PASSWORD` | OpenTofu, write-only | never in state |
| `jwt-secret-key` | `JWT_SECRET_KEY` | owner, by hand | `openssl rand -base64 64` |
| `mail-username` | `MAIL_USERNAME` | owner | |
| `mail-password` | `MAIL_PASSWORD` | owner | app password, not the account password |
| `system-email-address` | `SYSTEM_EMAIL_ADDRESS` | owner | |
| `google-api-key` | `GOOGLE_API_KEY` | OpenTofu (optional) or owner | backend key, IP-restricted to Cloud NAT |
| `google-map-api-key` | `GOOGLE_MAP_API_KEY` | OpenTofu (optional) or owner | browser key, referrer-restricted |
| `open-ai-api-key` | `OPEN_AI_API_KEY` | owner | |
| `client-address`, `greencity-server-address`, `greencityuser-server-address`, `greencity-ubs-server-address` | same, UPPER_SNAKE | owner | not secret, kept here to keep one source |
| `user-datasource-url`, `user-datasource-username`, `user-datasource-password` | `DATASOURCE_*` of GreenCityUser | OpenTofu (`cloudsql_database`) | own database `greencity_user` on the same instance (GC-21); password write-only |
| `testers-sign-in-token` | `TESTERS_SIGN_IN_TOKEN` (GreenCityUser) | OpenTofu, write-only | key for `POST /api/testers/sign-in`; bump `testers_token_version` to rotate |

GreenCityUser also reads `jwt-secret-key` (shared on purpose: GreenCity checks
the tokens it issues), `mail-*`, `system-email-address`, `google-api-key` and the
address secrets above; the mapping is in `greencity-chart/values-user-dev.yaml`.

Adding a value without leaving it in shell history:

```bash
gcloud secrets versions add gc-dev-jwt-secret-key --data-file=- <<< "$(openssl rand -base64 64)"
read -rs V && printf '%s' "$V" | gcloud secrets versions add gc-dev-mail-password --data-file=- ; unset V
```

## Who can read what

| Identity | Access |
|---|---|
| ESO (`principal://.../subject/ns/external-secrets/sa/external-secrets`) | `secretAccessor` on each `gc-dev-*` secret individually |
| App GSA `gc-app` | no Secret Manager access (gets env vars only); GCS backup bucket create/view; `signBlob` on itself |
| GitHub Actions | none (publishes images only) |
| Plan SA `gc-tofu-plan` | metadata only via `roles/viewer`; plan runs with `-refresh=false` |
| Owner | everything, interactively |

## Rotation

1. Add a new version in Secret Manager (or, for the DB password, bump
   `db_password_version` and `tofu apply`; for Maps keys create the new key first).
2. ESO refreshes the Kubernetes Secret within `refreshInterval` (1h), or force it:
   `kubectl -n greencity-dev annotate externalsecret greencity force-sync=$(date +%s) --overwrite`.
3. Stakater Reloader sees the Secret change and restarts the Deployment.
4. Check the app, then disable the old version:
   `gcloud secrets versions disable <old> --secret gc-dev-<name>`; destroy it after a week.

Per secret:

* **JWT key**: rotating logs every user out (old tokens fail validation). Do it off-hours.
* **DB password**: Tofu updates the Cloud SQL user and the secret in one apply; pods
  keep old connections until Reloader restarts them (seconds).
* **Mail password**: revoke the old app password in the mail account after the switch.
* **Google Maps keys**: create a new key with the same restrictions, add it as a new
  version, wait for the restart, then delete the old key in APIs & Services. Never
  reuse the keys leaked in upstream history.

## Database backups (GC-06)

* Primary backup: **Cloud SQL automated backups + point-in-time recovery** (7 days).
* Secondary: the app's `/database/backup` endpoint runs `pg_dump`, gzips the dump and
  stores `db-backups/backup-<UTC timestamp>.sql.gz` in `gc-<env>-db-backups` (30-day
  lifecycle). The database keeps the **object name**; `/database/backupFiles` returns
  **V4 signed URLs valid 15 minutes** (signed through IAM `signBlob`, no key file).
* Disabled by default (`GREENCITY_BACKUP_ENABLED=false`), so the app starts locally
  without any GCP configuration.
* **Known gap:** the runtime image (`eclipse-temurin:21-jre`) has **no `pg_dump`**,
  so the endpoint fails until either `postgresql-client-16` is added to the image or
  the dump runs as a Kubernetes CronJob (`postgres:16` image + the same bucket
  through Workload Identity). The CronJob is the recommended option: it keeps a
  database client out of the app image.
