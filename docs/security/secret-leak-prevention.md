# Secret leak prevention (GC-09)

Defense in depth, from the developer laptop to GitHub:

| Layer | Where | What it blocks | Bypassable by the dev? |
|---|---|---|---|
| 1. `pre-commit` hooks | `.pre-commit-config.yaml` | secrets, private keys, large blobs in **staged** changes; Dockerfile and workflow lint; commits to `main`/`develop`/`dev` | yes (`--no-verify`) |
| 2. Global git hook | `scripts/git-hooks/pre-commit` | secrets in **every** repo on the machine, even repos without pre-commit | yes |
| 3. CI `secret-scan` workflow | `.github/workflows/secret-scan.yml` | secrets in new commits of every push / PR (fails the check) | no, once it is a required check |
| 4. GitHub secret scanning + push protection | repo settings | known provider tokens are rejected **before** they land on GitHub | only with an audited bypass reason |

Layers 1 and 2 are a fast feedback loop. Layers 3 and 4 are the enforcement.

## 1. Local install (per clone)

```bash
# once per machine
pipx install pre-commit          # or: brew install pre-commit
# once per clone
pre-commit install
# optional: lint the files you are about to touch
pre-commit run --files <paths>
```

Notes:

* Hook revisions are pinned to commit SHAs. Update with `pre-commit autoupdate --freeze`
  and review the diff (gitleaks: check that the version did not go **down**; its latest
  release tag is not always on `master`).
* `gitleaks`, `hadolint` and `actionlint` are installed by pre-commit itself; no Docker
  or system binaries are needed (gitleaks builds with Go, which pre-commit bootstraps).
* `pre-commit run --all-files` currently reports whitespace / EOF issues in ~350 upstream
  files and old actions in the inherited `main.yml`. Hooks only run on the files you
  commit, so these get fixed as files are touched. Do not mass-reformat in a feature PR.
* `no-commit-to-branch` enforces Git Flow locally: work on `feature/*`, merge via PR.

## 2. Global hook for all repositories on the machine

`scripts/git-hooks/pre-commit` runs `gitleaks` on staged changes in any repo, uses the
repo's `.gitleaks.toml` when present, and then chains to the repo's own
`.git/hooks/pre-commit` (so `pre-commit install` keeps working).

```bash
# prerequisite: gitleaks binary (verify the checksum from the release page)
brew install gitleaks            # macOS; Linux: release tarball + sha256sum -c

mkdir -p ~/.config/git/hooks
cp scripts/git-hooks/pre-commit ~/.config/git/hooks/pre-commit
chmod +x ~/.config/git/hooks/pre-commit
git config --global core.hooksPath ~/.config/git/hooks
```

Undo with `git config --global --unset core.hooksPath`.
One-off bypass (think twice): `SKIP_GLOBAL_GITLEAKS=1 git commit ...`.

Alternative without `core.hooksPath`: let every new clone auto-install the repo's
pre-commit hooks when the repo has a `.pre-commit-config.yaml`:

```bash
git config --global init.templateDir ~/.git-template
pre-commit init-templatedir ~/.git-template
```

This only helps in repos that ship a pre-commit config, so the global hook above is the
stronger option.

## 3. CI: `secret-scan` workflow

* `pull_request` and `push`: scans only the new commits
  (`base..head`, or `<sha> --not origin/<default>` for a new branch) and **fails** on any
  finding. Make the check `gitleaks / diff` required in the branch ruleset (GC-02).
* `schedule` (weekly) and `workflow_dispatch`: scans the full history, never fails,
  writes a redacted table to the job summary and a redacted JSON artifact (14 days).
* Hardening: `permissions: {}` at the top, `contents: read` per job,
  `persist-credentials: false`, actions pinned by SHA, the gitleaks binary pinned by
  version and verified with SHA-256, untrusted event values passed through `env`.

## 4. GitHub secret scanning and push protection (repo settings)

The fork is public, so both are free. In **mainocean/greencity**:

1. Settings → **Advanced Security** (older UI: *Code security and analysis*).
2. **Secret Protection** → *Secret scanning* → **Enable**.
3. *Push protection* → **Enable**.
4. Optional: *Scan for non-provider patterns* and *Validity checks* → Enable.

Account-wide, for all your public repos: profile Settings → **Code security** →
*Push protection for yourself* → **Enable**.

Equivalent API call (needs a token with `repo` admin rights):

```bash
gh api -X PATCH repos/mainocean/greencity \
  -f 'security_and_analysis[secret_scanning][status]=enabled' \
  -f 'security_and_analysis[secret_scanning_push_protection][status]=enabled'
```

After enabling, GitHub will also open alerts for the historical findings below.
Close them as *revoked* / *used in tests* / *false positive* as triaged.

## Custom gitleaks rules (`.gitleaks.toml`)

The default rule set is extended with:

* `google-api-key-any-context`: the default `gcp-api-key` rule misses `AIza…` keys inside
  URLs (`?key=AIza…&callback=`), which is exactly how the Maps key is embedded in
  `management_places.html`. It also finds the 2024 key the default rules missed.
* `azure-storage-account-key` and `azure-sas-token` for Blob Storage credentials.

No path or regex allowlists. Handle false positives in this order:

1. Fix the code (e.g. build test JWTs at runtime instead of hard-coding them).
2. Inline `// gitleaks:allow` on the line, with a reason in review.
3. Fingerprint in `.gitleaksignore` (`commit:file:rule:line`), only after review.

## Known historical findings (inherited from upstream)

Full-history scan of `dev` on 2026-11-29 with this config: **24 findings** (redacted).
All were committed upstream (ita-social-projects/GreenCity) before the fork. They are
public anyway, so rewriting history in the fork does not un-leak them. The fix is:
never reuse them, use our own credentials from Azure Key Vault, and remove the one that
is still in the working tree (GC-08). Details and impact: project file
`gc-modernization/03-leaked-keys-and-vulns.md`.

| Date | Commit | File:Line | Rule | Triage |
|---|---|---|---|---|
| 2019-08-30 | `5d729ebdf` | `src/main/resources/application-prod.properties:3` | generic-api-key | upstream DB password, historic |
| 2019-08-30 | `fefd67aea` | `src/main/resources/liquibase.properties:3` | generic-api-key | upstream DB password, historic |
| 2019-08-30 | `b78dd4589` | `src/main/resources/application-prod.properties:3` | generic-api-key | upstream DB password, historic |
| 2019-08-30 | `f01bf0b1d` | `src/main/resources/application-prod.properties:3` | generic-api-key | upstream DB password, historic |
| 2019-09-12 | `a508be91d` | `src/test/java/greencity/security/service/impl/GoogleSecurityServiceImplTest.java:43` | jwt | test fixture |
| 2019-09-12 | `a508be91d` | `src/test/java/greencity/security/service/impl/GoogleSecurityServiceImplTest.java:60` | jwt | test fixture |
| 2019-11-11 | `8cb1ddc9f` | `.travis.yml:16` | sonar-api-token | upstream Sonar token, historic |
| 2019-12-08 | `4d66d20bb` | `src/test/java/greencity/security/providers/JwtAuthenticationProviderTest.java:39` | generic-api-key | test fixture |
| 2020-01-04 | `4b33bbbab` | `.travis.yml:18` | sonar-api-token | upstream Sonar token, historic |
| 2020-01-22 | `aa6374489` | `.travis.yml:18` | sonar-api-token | upstream Sonar token, historic |
| 2020-05-11 | `a03fca7fe` | `greencity-google.json:5` | private-key | **GCP service-account key** (project greencity-c5a3a), historic |
| 2020-08-10 | `a080c0736` | `core/src/test/java/greencity/controller/NewsSubscriberControllerTest.java:88` | generic-api-key | test fixture |
| 2020-09-01 | `5c57ee71b` | `.travis.yml:18` | sonar-api-token | upstream Sonar token, historic |
| 2020-09-29 | `ee30ec88d` | `core/src/main/resources/templates/core/management_places.html:308` | google-api-key-any-context | **Maps JS key, still in the working tree (line ~480)**, remove in GC-08 |
| 2020-10-08 | `98f9ad231` | `core/src/test/java/greencity/security/jwt/JwtToolTest.java:107` | generic-api-key | test fixture |
| 2020-12-06 | `0ac3a7bf1` | `core/src/test/java/greencity/webcontroller/TokenControllerTest.java:44` | generic-api-key | test fixture (JWT header only) |
| 2020-12-06 | `0ac3a7bf1` | `service/src/test/java/greencity/security/service/TokenServiceTest.java:25` | generic-api-key | test fixture |
| 2020-12-09 | `6a5b7fe38` | `service/src/main/java/greencity/security/service/TokenServiceImpl.java:16` | generic-api-key | false positive (JWT header constant) |
| 2022-06-07 | `bb112d61b` | `core/src/test/java/greencity/security/providers/JwtAuthenticationProviderTest.java:42` | generic-api-key | test fixture |
| 2022-07-20 | `8d7953d59` | `greencity-chart/README.md:33` | generic-api-key | false positive (base64 of a placeholder) |
| 2022-07-21 | `4ad67fe03` | `greencity-chart/README.md:41` | generic-api-key | false positive (base64 of a placeholder) |
| 2024-09-19 | `bef1b5465` | `core/src/main/resources/application-dev.properties:63` | google-api-key-any-context | **second Google API key** as property default, historic |
| 2024-09-19 | `bef1b5465` | `core/src/main/resources/application.properties:13` | google-api-key-any-context | **second Google API key** as property default, historic |
| 2025-09-06 | `19af854bc` | `core/src/main/resources/application-prod.properties:55` | facebook-secret | upstream Facebook app secret, historic |

`.gitleaksignore` is intentionally **not** added yet: fingerprints go in only after
review. Because pre-commit and the CI gate scan only new commits, these findings do not
block day-to-day work.

## If a secret leaks anyway

1. **Revoke / rotate first** (Key Vault, Google Cloud console, Azure portal). A pushed
   secret is compromised, even if the commit is removed seconds later.
2. Check provider logs for use of the leaked credential.
3. Remove it from the code and load it from Key Vault / env instead.
4. Only then, if the repo is still private or the leak is fresh, consider rewriting
   history with `git filter-repo` and ask GitHub Support to purge cached views.

## GCP additions

* `.gitleaks.toml` has a `gcp-service-account-key-json` rule. In our GCP project
  service-account keys cannot be created (GC-05 policy), so a match means either old
  upstream history or a real incident. The Azure rules stay: the history still contains
  Azure-shaped strings and the weekly history scan must keep seeing them.
* `.gitignore` blocks SA key files, `.env*`, `*.tfstate*`, `*.tfvars` (except
  `*.tfvars.example`), kubeconfigs, `.claude/gc/` and scan reports.
* Extra hooks run only when matching files are staged: `zizmor` (`.github/`),
  `tofu fmt` and `tflint` (`infra/`), `helm lint --strict` (`greencity-chart/`).
  `tofu`, `tflint` and `helm` come from `PATH`; on Linux install them from the official
  release tarballs and verify the published SHA-256, or run the same checks in CI only.

## Known finding until GC-08 is merged

`gitleaks dir .` on the full tree reports one finding: the hardcoded Google Maps key in
`core/src/main/resources/templates/core/management_places.html`. GC-08 removes it. It is
**not** added to `.gitleaksignore`.
