# Git Flow for mainocean/GreenCity

## Branches

| Branch | Purpose | Protected by |
|---|---|---|
| `main` | Production. Only release and hotfix PRs land here. | ruleset `main`: PR, no force-push, no deletion, linear history |
| `develop` | Integration, default branch. Every feature PR targets it. | ruleset `develop`: PR, no force-push, no deletion |
| `feature/GC-NN-short-name` | One task. Branched from fresh `develop`, merged by PR, then deleted. | - |
| `release/x.y.z` | Stabilise a release from `develop`, then PR into `main` and back-merge into `develop`. | - |
| `hotfix/short-name` | Urgent fix from `main`, PR into `main` and back into `develop`. | - |
| `dev` | Legacy upstream default. Kept until `develop` becomes the default branch, then deleted. | - |

Required status checks (added once GC-03 and GC-09 are merged, see
`scripts/git/apply-rulesets.sh --with-checks`): `gitleaks / diff`, `maven / verify`,
`trivy / fs`, `docker / build`.

## One task, one branch, one PR

```bash
git switch develop && git pull --ff-only
git switch -c feature/GC-NN-short-name
# work, commit
git push -u origin feature/GC-NN-short-name
gh pr create --repo mainocean/GreenCity -B develop --fill
```

* Commit and PR title format: `[GC-NN] - imperative description`, in English.
* After the merge the head branch is deleted automatically. Follow-up work starts a
  **new** branch from fresh `develop`; never add commits to a merged branch.
* Never push directly to `main` or `develop`; the local `no-commit-to-branch` hook and
  the rulesets both stop it.

## Fork safety

* PRs go to `mainocean/GreenCity` only. `gh pr create` in a fork defaults to the
  upstream repository, so always pass `--repo mainocean/GreenCity` (or run
  `gh repo set-default mainocean/GreenCity` once).
* The `upstream` remote is fetch-only:
  `git remote set-url --push upstream DISABLED`.

## Upstream changes after the history purge (rule 8)

After GC-10 the history of this fork is rewritten. From then on:

* **never** `git merge` / `git pull` from `ita-social-projects/GreenCity` and never
  press **Sync fork** on GitHub: either brings the old history, including the leaked
  keys, back;
* upstream changes come in only as a reviewed, squashed patch on a
  `feature/GC-NN-upstream-sync` branch:

```bash
git fetch upstream dev
git diff <last-imported-sha> upstream/dev > /tmp/upstream.patch
gitleaks stdin --redact < /tmp/upstream.patch
git apply --3way /tmp/upstream.patch
```

* the last imported upstream SHA is recorded in `docs/upstream-sync.md`.

## Remote branch cleanup

The inventory and the proposal are in `docs/branch-cleanup.md`. Deletion is a dry run
by default: `scripts/git/delete-remote-branches.sh`, then `--apply` after review.
