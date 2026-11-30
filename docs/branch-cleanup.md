# Remote branch cleanup (GC-02)

Snapshot of `origin` (mainocean/GreenCity) on 2026-11-30: 92 branches.
Fewer refs means a smaller and easier-to-verify history rewrite in GC-10.

**Proposal:** keep `main`, `develop`, `dev` (until the default branch is switched) and `feature/GC-*`;
delete everything else, including `gh-pages` (public copy of the repo with leaked keys, see GC-08).
No `archive/*` tags: they would keep the old history alive after GC-10.

Deletion runs only after explicit approval, in batches of 20, with `scripts/git/delete-remote-branches.sh`.

| Branch | Last commit | Merged into dev | Action |
|---|---|---|---|
| `feature/GC-01-local-run` | 2026-11-29 | yes | delete (PR #1 merged) |
| `dev` | 2026-11-29 | yes | keep |
| `dependabot/go_modules/chart-test/golang.org/x/crypto-0.52.0` | 2026-07-10 | no | delete |
| `dependabot/go_modules/chart-test/golang.org/x/net-0.55.0` | 2026-07-03 | no | delete |
| `feature/add-metrics-endpoint` | 2026-01-04 | no | delete |
| `gh-pages` | 2025-12-26 | no | delete |
| `update-prod-03-11` | 2025-11-03 | no | delete |
| `bugfix/7682/eco-places` | 2025-11-03 | no | delete |
| `task/9253/Create-a-single-point-of-configuration-for-the-logging-system` | 2025-10-29 | no | delete |
| `feature/1843/obtain-env-variables-from-azure-key-vault` | 2025-10-29 | no | delete |
| `copilot/conduct-code-audit` | 2025-10-09 | no | delete |
| `fix/9006-greencitymy-space-retrieving-friends-returns-400-bad-request-instead-of-200-ok-and-a-list-of-friends` | 2025-09-08 | yes | delete |
| `refactor/9028-remove-fondy-payment-system-functionality` | 2025-09-05 | yes | delete |
| `9013/fix-not-allowed-issue-with-payment` | 2025-09-05 | yes | delete |
| `dev-stable` | 2025-08-15 | yes | delete |
| `fix/sonar-issues` | 2025-08-04 | no | delete |
| `8321/split-greencity-and-greencity-user-refactor-changelogs` | 2025-07-15 | yes | delete |
| `8321/split-test` | 2025-07-14 | yes | delete |
| `8736-fix-link-in-messagenotification-when-user-sends-one-to-managers` | 2025-07-09 | yes | delete |
| `8032-feature-request-personalized-eco-fact-of-the-day-generation-and-retrieval` | 2025-07-02 | no | delete |
| `softservedata-patch-1` | 2025-06-25 | no | delete |
| `8665-ubs-payment-system-wayforpay-invalid-payment-request-returns-200-ok-instead-of-400-bad-request` | 2025-06-25 | yes | delete |
| `fix/8192-OpenAI-Integration` | 2025-06-23 | no | delete |
| `8672-order-controllerapi-api-returns-200-ok-when-entering-invalid-negative-courierid-at-ubslocationsbycouriercourierid-get-request` | 2025-06-19 | yes | delete |
| `fix/500-status-on-eco-news-like` | 2025-05-13 | no | delete |
| `8321/name-in-greencity` | 2025-05-13 | no | delete |
| `prod` | 2025-05-12 | no | delete |
| `8321/try-remove-language` | 2025-05-02 | no | delete |
| `bugs/8321/split-greencity-and-greencity-user` | 2025-05-01 | yes | delete |
| `fix/8192-OpenAI-integration` | 2025-04-27 | no | delete |
| `fix/8365-After-customer-creates-an-order-with-his-account-these-orders-are-not-displayed-in-Admin-view-All-orders` | 2025-04-25 | yes | delete |
| `feature/Add-prometheus-and-grafana` | 2025-04-24 | no | delete |
| `8277/add-external-dependency-greencity-prod` | 2025-04-22 | no | delete |
| `8245/feature/notification-search` | 2025-04-18 | no | delete |
| `synchronize-dev` | 2025-04-14 | no | delete |
| `integrate-nginx` | 2025-04-12 | no | delete |
| `8309/refactor-changelogs-prod` | 2025-04-12 | no | delete |
| `8309/refactor-changelogs` | 2025-04-12 | no | delete |
| `fix/swagger-403-status-error` | 2025-03-26 | yes | delete |
| `fix/swagger-403-status-code-error` | 2025-03-26 | yes | delete |
| `feature/implement-dotenv-checker-to-prevent-unexpected-behaviour-` | 2025-03-26 | no | delete |
| `bug/8230/fix-notification-sorting` | 2025-03-25 | yes | delete |
| `1643-integrate-logging-and-database-manager-starter` | 2025-03-19 | yes | delete |
| `docker-test-branch` | 2025-03-14 | no | delete |
| `prod032025` | 2025-03-03 | no | delete |
| `8179-greencity-fixed-a-bug-where-event-dislikes-were-not-returned-correctly-when-retrieving-an-eventdto` | 2025-02-25 | yes | delete |
| `8079-display-log-files` | 2025-02-24 | yes | delete |
| `bug/8071/fix/manage-adding-user-with-existing-email` | 2025-02-06 | no | delete |
| `bug/8065/fix/manegment-place-eco-places` | 2025-01-27 | no | delete |
| `refactor/habit-to-do-list` | 2025-01-12 | no | delete |
| `habit-statistics` | 2025-01-06 | no | delete |
| `fix-deploy2` | 2024-12-20 | no | delete |
| `migration/7943/refactor-changelogs` | 2024-12-19 | no | delete |
| `Configure-Rating-Calculation-Management` | 2024-10-21 | no | delete |
| `comment-like-by-socket` | 2024-10-09 | no | delete |
| `fix-pass-token-to-cookies` | 2024-09-30 | yes | delete |
| `admin-can-edit-events` | 2024-09-16 | no | delete |
| `prodstage` | 2024-09-12 | no | delete |
| `comments_tagging` | 2024-09-06 | yes | delete |
| `6321-tariffs-font-and-color-of-placeholders-dont-match-with-mock-up` | 2024-09-04 | yes | delete |
| `refactor-get-all-events-endpoint` | 2024-09-03 | no | delete |
| `admin-can-delete-events` | 2024-08-22 | no | delete |
| `Manage-Facts-of-the-day-dev` | 2024-08-21 | no | delete |
| `admin-creates-event` | 2024-08-19 | no | delete |
| `5868-transfer-endpoints-related-to-friends-from-greencityuser-to-greencity` | 2024-07-17 | yes | delete |
| `fix-images-for-events-update` | 2024-06-21 | no | delete |
| `database-backup` | 2024-06-06 | no | delete |
| `revert-7150-change-primitive-data-types` | 2024-05-21 | no | delete |
| `revert-get-events` | 2024-05-20 | yes | delete |
| `origin/#6956API-Edit-event]-Changes-in-the-event-can-be-saved-when-the-title-has-more-than-70-characters` | 2024-02-28 | no | delete |
| `origin/#6694-API]-Friend-list]-UserFriendDTO]-When-User-does-not-have-a-location-in-UserFriendDTO-all-UserLocationDTO-fields-are-set-to-null` | 2024-02-25 | no | delete |
| `origin/#6385_-API]-Friend-list,-DELETE/friends/{friendId}]-User-received-status-code-403-instead-of-400-when-left-id-field-empty-FOR-NEW-VERSION` | 2024-02-17 | yes | delete |
| `websoket_friend_online_status` | 2024-02-16 | no | delete |
| `online_status_of_user` | 2024-02-14 | no | delete |
| `docker-cors-problem` | 2024-02-14 | no | delete |
| `bugfix_6833` | 2024-01-22 | no | delete |
| `show_users_favorite_news` | 2024-01-19 | no | delete |
| `filter_for_favorite_events` | 2024-01-17 | no | delete |
| `bugfix_6398` | 2024-01-12 | no | delete |
| `prod1` | 2023-11-23 | no | delete |
| `dev-before-migration` | 2023-11-16 | yes | delete |
| `sonar-java17` | 2023-11-08 | no | delete |
| `socket-notification` | 2023-10-06 | yes | delete |
| `update-achievements` | 2023-10-05 | no | delete |
| `shopping-list-item-no-items-to_recommend` | 2023-07-20 | no | delete |
| `4753-management-user-change-status-debug` | 2022-11-15 | yes | delete |
| `role-fix-branch` | 2022-07-25 | no | delete |
| `bugfix/add-role-management` | 2022-07-25 | no | delete |
| `create_add_user_logic` | 2022-07-05 | no | delete |
| `achievements` | 2022-06-23 | no | delete |
| `devOps/test-branch` | 2022-02-18 | no | delete |
| `master` | 2021-12-30 | yes | delete |
