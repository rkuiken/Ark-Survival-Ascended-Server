# Project Status and Roadmap

## Project lineage

This repository is a fork of [AceKorneya/Ark-Survival-Ascended-Server](https://github.com/AceKorneya/Ark-Survival-Ascended-Server).

The upstream project and its historical functionality remain the work of the original maintainers. This fork preserves that foundation while developing additional improvements for safer operation, backups, testing, and long-running server management.

Upstream is configured as the `upstream` Git remote, and this fork is published through the `origin` remote.

## What this fork focuses on

- Safer concurrent operation of the manager and server instances.
- More reliable backup creation and verification.
- Better readiness detection and operational checks.
- Automated shell tests and integration smoke tests.
- Small, reviewable changes that are easier to validate and maintain.

## What we have done

The current development branch contains the following fork-specific work:

- [x] Added host-side manager operation locks.
- [x] Added per-instance and global lock scopes.
- [x] Added shared and exclusive manager lock modes.
- [x] Enforced locks in service dispatch and global manager actions.
- [x] Fixed readiness detection for current server images.
- [x] Added atomic, verified server backups.
- [x] Included server configuration in verified backups.
- [x] Added SaveWorld verification before creating backups.
- [x] Added unit-test assertions and executable-permission fixes.
- [x] Added Restic snapshot backups for server saves and configuration.
- [x] Added incremental and retention backup commands with configurable policies.
- [x] Added NAS/SFTP repository configuration with passwordless SSH-key support.
- [x] Added systemd services and timers for scheduled incremental backups and retention.
- [x] Added an interactive backup setup wizard, including Restic installation checks.
- [x] Added a portable launcher and removed assumptions that the project lives in one fixed directory.
- [x] Validated the backup workflow against a Debian VM and NAS repository.

This list describes changes in this fork; it does not claim ownership of the upstream project or its existing features.

## Current development focus

### Backup safety

- [x] Confirm that backup verification fails safely and reports useful diagnostics.
- [x] Exercise incremental backup behavior against a Restic repository.
- [x] Keep backup changes compatible with the existing server layout and configuration.
- [x] Add configurable retention for latest, daily, weekly, and monthly snapshots.
- [ ] Exercise restore behavior and document a complete recovery procedure.
- [ ] Test backup and restore behavior with multiple server instances.

### Operation safety

- [x] Review manager actions for correct lock scope and failure cleanup.
- [x] Ensure concurrent commands cannot corrupt shared state.
- [x] Verify lock behavior with unit tests, including shared and exclusive actions.
- [ ] Complete an end-to-end audit of every manager action and recovery path.

### Test coverage

- Expand unit coverage around failure paths and interrupted operations.
- Keep ShellCheck, syntax checks, unit tests, and Docker smoke tests passing.
- Add regression tests whenever a production issue is fixed.

### Documentation

- Document the fork-specific behavior and operational assumptions.
- Keep examples aligned with the current scripts and Docker configuration.
- [x] Document the full-repository installation approach and optional Restic setup.
- Make the distinction between upstream functionality and fork changes clear to users.

## What we will do

Development will follow three major phases. The order is intentional: the management behavior should be stable and proven before it is used in a mixed physical cluster, and the web interface should be built on top of that reliable foundation.

### Phase 1 — Resolve known issues and match the current Windows setup

The Windows installation is the behavioral reference for the new setup. The goal is for update, backup, restore, start, stop, restart, status, and related management operations to behave consistently with how the servers are currently operated on Windows.

- [x] Resolve the known issues identified during the current development work around locks, readiness, permissions, and backups.
- [ ] Compare update behavior with the existing Windows workflow.
- [ ] Compare backup and restore behavior with the existing Windows workflow.
- [x] Implement frequent incremental backups and weekly/monthly retention as the Linux equivalent of the current Windows backup model.
- [x] Include changed server data and configuration in Restic snapshots.
- [x] Provide an installation-time option to configure and enable scheduled backups.
- [ ] Verify start, stop, restart, and status behavior against the existing Windows workflow.
- [ ] Complete a broader audit of update, backup, restore, rollback, and recovery workflows.
- [ ] Improve recovery behavior after interrupted or partially completed operations.
- [ ] Add focused tests for failure paths, multi-instance operation, and concurrent-management scenarios.
- [ ] Review logging and error messages so operational failures are easier to diagnose.
- [ ] Document any intentional differences between the Linux/Proxmox setup and the Windows setup.

### Phase 2 — Validate a shared mixed-platform cluster

After Phase 1 is stable, validate a cluster shared by the existing physical Windows server and the new setup:

- [ ] Keep the two existing instances running on the physical Windows server.
- [ ] Add one instance running in the new Linux/Proxmox setup.
- [ ] Confirm that all instances can participate in the same cluster as intended.
- [ ] Verify cross-instance travel, shared cluster data, saves, backups, updates, and recovery.
- [ ] Test behavior when one physical server or one instance is unavailable.
- [ ] Document the final network, storage, permissions, and operational requirements.

### Phase 3 — Add a web control and monitoring interface

Once the command-line management and mixed-platform cluster are proven, add a web application for operating and monitoring the instances:

- [ ] Define the minimum control and monitoring requirements.
- [ ] Display instance status, health, logs, resource usage, and recent actions.
- [ ] Support safe start, stop, restart, update, backup, and restore actions.
- [ ] Add authentication and authorization before exposing control actions.
- [ ] Provide clear warnings and confirmation for disruptive operations.
- [ ] Record an audit history of actions and outcomes.
- [ ] Keep the web interface as a client of the tested management layer rather than duplicating server logic.

### Ongoing project maintenance

- [ ] Keep the fork synchronized with relevant upstream improvements while preserving fork-specific changes.
- [ ] Document a repeatable release and change-review process.


## Development workflow

1. Describe the problem or improvement in an issue or task.
2. Make the smallest focused change on a dedicated branch.
3. Add or update tests for behavior that changed.
4. Run the local checks before opening a pull request.
5. Review the GitHub Actions results and inspect the affected operational paths.
6. Merge only after the behavior, tests, and documentation agree.

For changes that may affect live servers, testing should include a safe or disposable environment before production use.

## Validation currently available

The repository currently runs GitHub Actions for:

- ShellCheck and shell syntax checks.
- Unit tests.
- Docker integration smoke tests.

These checks are a baseline, not a guarantee that every production environment behaves identically. Changes involving storage, Docker, updates, backups, or live server state should still be tested in an appropriate environment.

## Relationship with upstream

Upstream remains the reference point for the original project. When practical, this fork should:

- Credit upstream clearly.
- Avoid presenting inherited functionality as fork-created work.
- Keep fork-specific commits focused and easy to identify.
- Consider upstreaming generally useful fixes when they fit the original project.
