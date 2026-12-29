#!/usr/bin/env bats

load '../test_helper/bats-support/load.bash'
load '../test_helper/bats-assert/load.bash'
load '../test_helper/project.bash'

@test "restic backup helper collects world config compose and cluster paths" {
    run env \
        REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/restic-backup" \
        bash -lc '
            set -e

            mkdir -p \
                "$BASE_DIR/Instance_demo/Saved/SavedArks" \
                "$BASE_DIR/Instance_demo/Saved/Config/WindowsServer" \
                "$BASE_DIR/cluster"

            touch "$BASE_DIR/Instance_demo/docker-compose-demo.yaml"

            source "$REPO_ROOT/scripts/restic_backup.sh"

            restic_backup_collect_paths "demo"

            printf "count=%s\n" "${#RESTIC_BACKUP_PATHS[@]}"
            printf "path=%s\n" "${RESTIC_BACKUP_PATHS[@]}"
        '

    assert_success
    assert_output --partial "count=4"
    assert_output --partial "path=$BATS_TEST_TMPDIR/restic-backup/Instance_demo/Saved/SavedArks"
    assert_output --partial "path=$BATS_TEST_TMPDIR/restic-backup/Instance_demo/Saved/Config/WindowsServer"
    assert_output --partial "path=$BATS_TEST_TMPDIR/restic-backup/Instance_demo/docker-compose-demo.yaml"
    assert_output --partial "path=$BATS_TEST_TMPDIR/restic-backup/cluster"
}

@test "restic backup helper omits cluster when the shared directory is absent" {
    run env \
        REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/no-cluster" \
        bash -lc '
            set -e

            mkdir -p \
                "$BASE_DIR/Instance_demo/Saved/SavedArks" \
                "$BASE_DIR/Instance_demo/Saved/Config/WindowsServer"

            touch "$BASE_DIR/Instance_demo/docker-compose-demo.yaml"

            source "$REPO_ROOT/scripts/restic_backup.sh"

            restic_backup_collect_paths "demo"

            printf "count=%s\n" "${#RESTIC_BACKUP_PATHS[@]}"
            printf "path=%s\n" "${RESTIC_BACKUP_PATHS[@]}"
        '

    assert_success
    assert_output --partial "count=3"
    refute_output --partial "path=$BATS_TEST_TMPDIR/no-cluster/cluster"
}

@test "restic backup helper rejects missing required instance data" {
    run env \
        REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/missing-config" \
        bash -lc '
            mkdir -p "$BASE_DIR/Instance_demo/Saved/SavedArks"

            touch "$BASE_DIR/Instance_demo/docker-compose-demo.yaml"

            source "$REPO_ROOT/scripts/restic_backup.sh"

            if restic_backup_collect_paths "demo"; then
                echo "Path collection unexpectedly succeeded."
                exit 1
            fi

            printf "count=%s\n" "${#RESTIC_BACKUP_PATHS[@]}"
        '

    assert_success
    assert_output --partial "Restic backup error: required path does not exist:"
    assert_output --partial "Instance_demo/Saved/Config/WindowsServer"
    assert_output --partial "count=0"
}

@test "restic backup helper loads repository and password file configuration" {
    run env \
        REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/restic-config" \
        bash -lc '
            set -e

            config_dir="$BASE_DIR/config/POK-manager"
            password_file="$BASE_DIR/restic-password"

            mkdir -p "$config_dir"
            printf "test-password\n" > "$password_file"
            chmod 600 "$password_file"

            cat > "$config_dir/restic.conf" <<EOF
RESTIC_REPOSITORY=sftp:ark-backup-nas:ARK-Restic/ark-server-repository
RESTIC_PASSWORD_FILE=$password_file
EOF

            source "$REPO_ROOT/scripts/restic_backup.sh"

            restic_backup_load_config

            printf "repository=%s\n" "$RESTIC_REPOSITORY"
            printf "password_file=%s\n" "$RESTIC_PASSWORD_FILE"
        '

    assert_success
    assert_output --partial "repository=sftp:ark-backup-nas:ARK-Restic/ark-server-repository"
    assert_output --partial "password_file=$BATS_TEST_TMPDIR/restic-config/restic-password"
}

@test "restic backup helper creates a tagged instance snapshot" {
    run env \
        REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/restic-snapshot" \
        bash -lc '
            set -e

            config_dir="$BASE_DIR/config/POK-manager"
            instance_dir="$BASE_DIR/Instance_demo"
            fake_bin="$BASE_DIR/fake-bin"
            password_file="$BASE_DIR/restic-password"

            mkdir -p \
                "$config_dir" \
                "$instance_dir/Saved/SavedArks" \
                "$instance_dir/Saved/Config/WindowsServer" \
                "$fake_bin"

            touch "$instance_dir/docker-compose-demo.yaml"
            printf "test-password\n" > "$password_file"
            chmod 600 "$password_file"

            cat > "$config_dir/restic.conf" <<EOF
RESTIC_REPOSITORY=sftp:ark-backup-nas:ARK-Restic/ark-server-repository
RESTIC_PASSWORD_FILE=$password_file
EOF

            cat > "$fake_bin/restic" <<EOF
#!/usr/bin/env bash
printf "arg=%s\n" "\$@" > "\$RESTIC_ARGUMENT_LOG"
EOF
            chmod +x "$fake_bin/restic"

            export PATH="$fake_bin:$PATH"
            export RESTIC_ARGUMENT_LOG="$BASE_DIR/restic-arguments.log"

            source "$REPO_ROOT/scripts/restic_backup.sh"

            restic_backup_instance "demo"

            cat "$RESTIC_ARGUMENT_LOG"
        '

    assert_success
    assert_output --partial "arg=--repo"
    assert_output --partial "arg=sftp:ark-backup-nas:ARK-Restic/ark-server-repository"
    assert_output --partial "arg=--password-file"
    assert_output --partial "arg=backup"
    assert_output --partial "arg=$BATS_TEST_TMPDIR/restic-snapshot/Instance_demo/Saved/SavedArks"
    assert_output --partial "arg=$BATS_TEST_TMPDIR/restic-snapshot/Instance_demo/Saved/Config/WindowsServer"
    assert_output --partial "arg=$BATS_TEST_TMPDIR/restic-snapshot/Instance_demo/docker-compose-demo.yaml"
    assert_output --partial "arg=ark"
    assert_output --partial "arg=instance-demo"
}

@test "POK-manager loads the Restic backup helper when BASE_DIR is overridden" {
    run env \
        REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/manager-base" \
        POK_MANAGER_TEST_MODE=1 \
        bash -lc '
            set -e

            source "$REPO_ROOT/POK-manager.sh"

            declare -F restic_backup_instance >/dev/null
            echo "restic-helper=loaded"
        '

    assert_success
    assert_output --partial "restic-helper=loaded"
}

@test "incremental backup verifies SaveWorld before creating a Restic snapshot" {
    run env \
        REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/incremental-manager" \
        POK_MANAGER_TEST_MODE=1 \
        bash -lc '
            set -e

            source "$REPO_ROOT/POK-manager.sh"

            events=()

            _instance_has_running_server_process() {
                events+=("probe:$1")
                return 0
            }

            _run_parallel_shutdown_stage() {
                events+=("save:$1:$3")
                return 0
            }

            restic_backup_instance() {
                events+=("restic:$1")
                return 0
            }

            _backup_instance_incremental "demo"

            expected_events=(
                "probe:demo"
                "save:-verify-save:demo"
                "restic:demo"
            )

            test "${#events[@]}" -eq "${#expected_events[@]}"

            for index in "${!expected_events[@]}"; do
                test "${events[$index]}" = "${expected_events[$index]}"
            done

            printf "%s\n" "${events[@]}"
        '

    assert_success
    assert_output --partial "save:-verify-save:demo"
    assert_output --partial "restic:demo"
}

@test "incremental backup skips Restic when SaveWorld verification fails" {
    run env \
        REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/incremental-failure" \
        POK_MANAGER_TEST_MODE=1 \
        bash -lc '
            set -e

            source "$REPO_ROOT/POK-manager.sh"

            restic_called=false

            _instance_has_running_server_process() {
                return 0
            }

            _run_parallel_shutdown_stage() {
                return 1
            }

            restic_backup_instance() {
                restic_called=true
                return 0
            }

            if _backup_instance_incremental "demo"; then
                echo "Incremental backup unexpectedly succeeded."
                exit 1
            fi

            test "$restic_called" = false
        '

    assert_success
    assert_output --partial "SaveWorld verification failed"
    assert_output --partial "Restic snapshot was not created"
}

@test "manage_service routes incremental backups to the Restic orchestration helper" {
    run env \
        REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/manage-incremental" \
        POK_MANAGER_TEST_MODE=1 \
        bash -lc '
            set -e

            source "$REPO_ROOT/POK-manager.sh"

            _manage_service_acquire_action_locks() {
                return 0
            }

            get_docker_compose_cmd() {
                :
            }

            adjust_docker_permissions() {
                echo "docker-adjusted"
            }

            _backup_instance_incremental() {
                echo "incremental:$1"
            }

            manage_service -backup-incremental demo
        '
    assert_success
    assert_output --partial "docker-adjusted"
    assert_output --partial "incremental:demo"
}

@test "incremental backup skips SaveWorld when the instance is stopped" {
    run env \
        REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/incremental-stopped" \
        POK_MANAGER_TEST_MODE=1 \
        bash -lc '
            set -e

            source "$REPO_ROOT/POK-manager.sh"

            events=()

            _instance_has_running_server_process() {
                events+=("probe:$1")
                return 1
            }

            _run_parallel_shutdown_stage() {
                events+=("save:$1")
                return 0
            }

            restic_backup_instance() {
                events+=("restic:$1")
                return 0
            }

            _backup_instance_incremental "demo"

            test "${#events[@]}" -eq 2
            test "${events[0]}" = "probe:demo"
            test "${events[1]}" = "restic:demo"

            printf "%s\n" "${events[@]}"
        '

    assert_success
    assert_output --partial "No running ASA process detected"
    assert_output --partial "restic:demo"
    refute_output --partial "save:"
}

@test "restic retention applies configured snapshot policy" {
    run env \
        REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/restic-retention" \
        bash -lc '
            set -e

            config_dir="$BASE_DIR/config/POK-manager"
            fake_bin="$BASE_DIR/fake-bin"
            password_file="$BASE_DIR/restic-password"

            mkdir -p "$config_dir" "$fake_bin"
            printf "test-password\n" > "$password_file"
            chmod 600 "$password_file"

            cat > "$config_dir/restic.conf" <<EOF
RESTIC_REPOSITORY=sftp:ark-backup-nas:ARK-Restic/ark-server-repository
RESTIC_PASSWORD_FILE=$password_file
RESTIC_KEEP_LAST=48
RESTIC_KEEP_DAILY=14
RESTIC_KEEP_WEEKLY=8
RESTIC_KEEP_MONTHLY=6
EOF
            cat > "$fake_bin/restic" <<EOF
#!/usr/bin/env bash
printf "arg=%s\n" "\$@" > "$BASE_DIR/restic-arguments.log"
EOF
            chmod +x "$fake_bin/restic"

            export PATH="$fake_bin:$PATH"
            export RESTIC_ARGUMENT_LOG="$BASE_DIR/restic-arguments.log"

            source "$REPO_ROOT/scripts/restic_backup.sh"

            restic_backup_apply_retention "demo"

            cat "$BASE_DIR/restic-arguments.log"
        '

    assert_success
    assert_output --partial "arg=forget"
    assert_output --partial "arg=instance-demo"
    assert_output --partial "arg=48"
    assert_output --partial "arg=14"
    assert_output --partial "arg=8"
    assert_output --partial "arg=6"
    assert_output --partial "arg=--prune"
}

@test "manage_service routes retention to the Restic retention helper" {
    run env \
        REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/manage-retention" \
        POK_MANAGER_TEST_MODE=1 \
        bash -lc '
            set -e

            source "$REPO_ROOT/POK-manager.sh"

            _manage_service_acquire_action_locks() {
                return 0
            }

            restic_backup_apply_retention() {
                echo "retention:$1"
            }

            manage_service -backup-retention demo
        '

    assert_success
    assert_output --partial "retention:demo"
}