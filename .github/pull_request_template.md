## Summary

<!-- What changes and why. Link the task: GC-NN. -->

## Security notes

<!-- Secrets, permissions, network exposure, new dependencies. Write "none" if none. -->

## How to test

<!-- Exact commands and the expected result. -->

## Rollback

<!-- How to undo: revert the PR, roll back the image digest, tofu plan to previous state... -->

## Checklist

- [ ] Branch is `feature/GC-NN-*` and targets `develop` in `mainocean/GreenCity`
- [ ] Commit messages follow `[GC-NN] - imperative description`
- [ ] `pre-commit run --files <changed files>` passes
- [ ] No secrets, `.env*`, `*.tfstate*`, kubeconfigs or key files in the diff
- [ ] Docs updated (`docs/`) when behaviour or setup changes
