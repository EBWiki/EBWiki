# EBWiki delivery lifecycle

Drafted December 3, 2026. Use this page to prepare and verify a change. Product approval, live behavior and operational handoff still require evidence for each release.

## Intended outcome

Find a case by name and location, check its sources and understand what happened after the incident.

## System and environments

Rails serves the case archive and PostgreSQL supports case search. The public maintenance layer is a separate deployment.

Confirm the selected public or review deployment with its maintainer and pin the version in the release issue.

## Planning and design

For a new change, identify the primary task and the consequence if search quality, editorial provenance and staging mail isolation fails. Add a user-facing acceptance check and a recovery check to the existing work item. When a change alters routing, storage, a dependency or a publishing rule, document the prior design, the selected option and the implications in the repository. Confirm who owns the change and who makes the release decision.

## Build, review and release

On an approved staging build, verify exact-name and ambiguous search, source links, an authorized correction and the visible case history. Before saving edits, verify mail isolation with a mock follower. On public recovery, record the maintenance version, archive target, database restore check and rollback owner. The repository’s deployment references span different platforms. Confirm the live app origin before issuing release commands.

Before an owner accepts a release, record the scoped change, source revision, environment, verification result, deployment owner and previous approved version. After deployment, rerun the highest-value task and attach the result. If it fails, use the recovery steps for the actual hosting target. Confirm state and routing before marking the incident resolved. For code that changes user behavior, update the relevant user and operator documentation in the same change.

## Operation and retirement

Watch archive availability and broken case citations. Review editorial correction evidence monthly and the restore procedure before any migration.

After a failure, record impact, recovery and follow-up. Review ownership and outstanding risks monthly. At retirement, capture the owner decision, handling of routes and retained records, and the final verification.

## Existing repository references

- [DEPLOYING.md](DEPLOYING.md)
- [DEVELOPMENT.md](DEVELOPMENT.md)
- [MAPPING_CASES.md](MAPPING_CASES.md)
- [routes.rb](../config/routes.rb)

