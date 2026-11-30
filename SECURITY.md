# Security policy

This repository is a course fork of
[ita-social-projects/GreenCity](https://github.com/ita-social-projects/GreenCity),
deployed to the owner's own Google Cloud project.

## Reporting a vulnerability

Please use **GitHub private vulnerability reporting**
(Security tab -> "Report a vulnerability"). Do not open a public issue for security
problems and do not include working secrets in the report.

You can expect an acknowledgement within 7 days.

## Scope

- Code, workflows, Helm chart and infrastructure code in this repository.
- Vulnerabilities in the upstream project should also be reported to the upstream
  maintainers.

## Known issues

Secrets that leaked in the inherited upstream history are documented in
`docs/security/secret-leak-prevention.md` (redacted). They belong to upstream
accounts and are never used by this deployment; all secrets of this deployment live
in Google Secret Manager.
