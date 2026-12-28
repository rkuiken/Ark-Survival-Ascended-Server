#!/usr/bin/env bats

load '../test_helper/bats-support/load.bash'
load '../test_helper/bats-assert/load.bash'
load '../test_helper/project.bash'

@test "backup archive validation accepts world and config in one archive" {
    fixture_dir="$BATS_TEST_TMPDIR/valid-source"
    archive_path="$BATS_TEST_TMPDIR/valid-backup.tar.gz"

    mkdir -p "$fixture_dir/SavedArks" "$fixture_dir/Config/WindowsServer"

    printf '%s\n' "world-data" > "$fixture_dir/SavedArks/TheIsland_WP.ark"
    printf '%s\n' "[ServerSettings]" > "$fixture_dir/Config/WindowsServer/GameUserSettings.ini"

    tar -czf "$archive_path" -C "$fixture_dir" "SavedArks" "Config/WindowsServer"

    run env REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/manager-base" \
        ARCHIVE_PATH="$archive_path" \
        POK_MANAGER_TEST_MODE=1 bash -lc '
            source "$REPO_ROOT/POK-manager.sh"
            _backup_archive_is_valid "$ARCHIVE_PATH"
        '

    assert_success
}

@test "backup archive validation rejects an archive without config" {
    fixture_dir="$BATS_TEST_TMPDIR/world-only-source"
    archive_path="$BATS_TEST_TMPDIR/world-only-backup.tar.gz"

    mkdir -p "$fixture_dir/SavedArks"
    printf '%s\n' "world-data" > "$fixture_dir/SavedArks/TheIsland_WP.ark"
    tar -czf "$archive_path" -C "$fixture_dir" "SavedArks"

    run env REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/manager-base" \
        ARCHIVE_PATH="$archive_path" \
        POK_MANAGER_TEST_MODE=1 bash -lc '
            source "$REPO_ROOT/POK-manager.sh"
            _backup_archive_is_valid "$ARCHIVE_PATH"
        '

    assert_failure
}

@test "backup archive validation rejects empty corrupt and unrelated archives" {
    fixture_dir="$BATS_TEST_TMPDIR/invalid-source"
    empty_archive="$BATS_TEST_TMPDIR/empty-backup.tar.gz"
    corrupt_archive="$BATS_TEST_TMPDIR/corrupt-backup.tar.gz"
    unrelated_archive="$BATS_TEST_TMPDIR/unrelated-backup.tar.gz"

    mkdir -p "$fixture_dir/OtherData"
    printf '%s\n' "not-a-save" > "$fixture_dir/OtherData/file.txt"
    : > "$empty_archive"
    printf '%s\n' "not a tar archive" > "$corrupt_archive"
    tar -czf "$unrelated_archive" -C "$fixture_dir" "OtherData"

    run env REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/manager-base" \
        EMPTY_ARCHIVE="$empty_archive" \
        CORRUPT_ARCHIVE="$corrupt_archive" \
        UNRELATED_ARCHIVE="$unrelated_archive" \
        POK_MANAGER_TEST_MODE=1 bash -lc '
            set -e
            source "$REPO_ROOT/POK-manager.sh"

            if _backup_archive_is_valid "$EMPTY_ARCHIVE"; then
                echo "Empty archive was unexpectedly accepted"
                exit 1
            fi

            if _backup_archive_is_valid "$CORRUPT_ARCHIVE"; then
                echo "Corrupt archive was unexpectedly accepted"
                exit 1
            fi

            if _backup_archive_is_valid "$UNRELATED_ARCHIVE"; then
                echo "Unrelated archive was unexpectedly accepted"
                exit 1
            fi

            echo "invalid archives rejected"
        '

    assert_success
    assert_output --partial "invalid archives rejected"
}

@test "single-instance backup publishes world and config in one verified archive" {
    base_dir="$BATS_TEST_TMPDIR/manager-base"
    saved_arks_dir="$base_dir/Instance_demo/Saved/SavedArks"
    config_dir="$base_dir/Instance_demo/Saved/Config/WindowsServer"

    mkdir -p "$saved_arks_dir" "$config_dir"
    printf '%s\n' "world-data" > "$saved_arks_dir/TheIsland_WP.ark"
    printf '%s\n' "[ServerSettings]" > "$config_dir/GameUserSettings.ini"

    run env REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$base_dir" \
        USER_TIMEZONE="UTC" \
        POK_MANAGER_TEST_MODE=1 bash -lc '
            set -e
            source "$REPO_ROOT/POK-manager.sh"

            backup_single_instance "demo"

            shopt -s nullglob
            archives=(
                "$BASE_DIR"/backups/demo/demo_backup_*.tar.gz
                "$BASE_DIR"/backups/demo/demo_backup_*.tar.zst
            )
            partial_archives=(
                "$BASE_DIR"/backups/demo/.*.partial.tar.gz
                "$BASE_DIR"/backups/demo/.*.partial.tar.zst
            )

            test "${#archives[@]}" -eq 1
            test "${#partial_archives[@]}" -eq 0
            _backup_archive_is_valid "${archives[0]}"

            printf "archive=%s\n" "${archives[0]}"

            archive_listing="$(tar -taf "${archives[0]}")"

            printf '%s\n' "$archive_listing" | grep -q '^SavedArks/TheIsland_WP\.ark$'
            printf '%s\n' "$archive_listing" | grep -q '^Config/WindowsServer/GameUserSettings\.ini$'
        '

    assert_success
    assert_output --partial "Backup created and verified:"
    assert_output --partial "archive="
}

@test "restore extracts world and config and repairs both directories" {
    base_dir="$BATS_TEST_TMPDIR/manager-base"
    fixture_dir="$BATS_TEST_TMPDIR/restore-source"
    backup_dir="$base_dir/backups/demo"
    archive_path="$backup_dir/demo_backup_test.tar.gz"

    mkdir -p "$fixture_dir/SavedArks" "$fixture_dir/Config/WindowsServer" "$backup_dir"

    printf '%s\n' "restored-world" > "$fixture_dir/SavedArks/TheIsland_WP.ark"
    printf '%s\n' "[ServerSettings]" > "$fixture_dir/Config/WindowsServer/GameUserSettings.ini"

    tar -czf "$archive_path" -C "$fixture_dir" "SavedArks" "Config/WindowsServer"

    run env REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$base_dir" \
        POK_MANAGER_TEST_MODE=1 bash -lc '
            set -e
            source "$REPO_ROOT/POK-manager.sh"

            ownership_log="$BASE_DIR/ownership_log"

            list_running_instances() {
                return 0
            }

            adjust_ownership_and_permissions() {
                printf "%s\n" "$1" >> "$ownership_log"
            }

            restore_instance "demo" <<< "1"

            test -f "$BASE_DIR/Instance_demo/Saved/SavedArks/TheIsland_WP.ark"
            test -f "$BASE_DIR/Instance_demo/Saved/Config/WindowsServer/GameUserSettings.ini"

            grep -Fxq "$BASE_DIR/Instance_demo/Saved/SavedArks" "$ownership_log"
            grep -Fxq "$BASE_DIR/Instance_demo/Saved/Config/WindowsServer" "$ownership_log"
        '

    assert_success
    assert_output --partial "Backup restored successfully!"
}

@test "running instance backup verifies SaveWorld before archive and rotation" {
    run env REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/manager-base" \
        POK_MANAGER_TEST_MODE=1 bash -lc '
            set -e
            source "$REPO_ROOT/POK-manager.sh"

            events=()

            read_backup_config() {
                events+=("config:$1")
                max_backups=10
                max_size_gb=10
            }

            _instance_has_running_server_process() {
                events+=("probe:$1")
                return 0
            }

            _run_parallel_shutdown_stage() {
                events+=("save:$1:${*:3}")
                return 0
            }

            backup_single_instance() {
                events+=("backup:$1")
                return 0
            }

            manage_backup_rotation() {
                events+=("rotation:$1")
                return 0
            }

            _backup_instance_and_rotate "demo"

            expected_events=(
                "config:demo"
                "probe:demo"
                "save:-verify-save:demo"
                "backup:demo"
                "rotation:demo"
            )

            test "${#events[@]}" -eq "${#expected_events[@]}"

            for index in "${!expected_events[@]}"; do
                test "${events[$index]}" = "${expected_events[$index]}"
            done

            printf "%s\n" "${events[@]}"
        '

    assert_success
    assert_output --partial "save:-verify-save:demo"
}

@test "failed SaveWorld verification skips archive creation and rotation" {
    run env REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/manager-base" \
        POK_MANAGER_TEST_MODE=1 bash -lc '
            set -e
            source "$REPO_ROOT/POK-manager.sh"

            events=()

            read_backup_config() {
                events+=("config:$1")
                max_backups=10
                max_size_gb=10
            }

            _instance_has_running_server_process() {
                events+=("probe:$1")
                return 0
            }

            _run_parallel_shutdown_stage() {
                events+=("save:$1:${*:3}")
                return 1
            }

            backup_single_instance() {
                events+=("backup:$1")
                return 0
            }

            manage_backup_rotation() {
                events+=("rotation:$1")
                return 0
            }

            if _backup_instance_and_rotate "demo"; then
                echo "Backup unexpectedly succeeded"
                exit 1
            fi

            expected_events=(
                "config:demo"
                "probe:demo"
                "save:-verify-save:demo"
            )

            test "${#events[@]}" -eq "${#expected_events[@]}"

            for index in "${!expected_events[@]}"; do
                test "${events[$index]}" = "${expected_events[$index]}"
            done

            printf "%s\n" "${events[@]}"
        '

    assert_success
    assert_output --partial "SaveWorld verification failed"
    assert_output --partial "rotation was skipped"
    refute_output --partial "backup:demo"
    refute_output --partial "rotation:demo"
}

@test "stopped instance backup skips SaveWorld and archives existing files" {
    run env REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/manager-base" \
        POK_MANAGER_TEST_MODE=1 bash -lc '
            set -e
            source "$REPO_ROOT/POK-manager.sh"

            events=()

            read_backup_config() {
                events+=("config:$1")
                max_backups=10
                max_size_gb=10
            }

            _instance_has_running_server_process() {
                events+=("probe:$1")
                return 1
            }

            _run_parallel_shutdown_stage() {
                events+=("save:$1:${*:3}")
                return 0
            }

            backup_single_instance() {
                events+=("backup:$1")
                return 0
            }

            manage_backup_rotation() {
                events+=("rotation:$1")
                return 0
            }

            _backup_instance_and_rotate "demo"

            expected_events=(
                "config:demo"
                "probe:demo"
                "backup:demo"
                "rotation:demo"
            )

            test "${#events[@]}" -eq "${#expected_events[@]}"

            for index in "${!expected_events[@]}"; do
                test "${events[$index]}" = "${expected_events[$index]}"
            done

            printf "%s\n" "${events[@]}"
        '

    assert_success
    assert_output --partial "No running ASA process detected"
    assert_output --partial "backup:demo"
    assert_output --partial "rotation:demo"
    refute_output --partial "save:-verify-save"
}

@test "failed backup preserves existing archives and skips rotation" {
    run env REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/manager-base" \
        POK_MANAGER_TEST_MODE=1 bash -lc '
            set -e
            source "$REPO_ROOT/POK-manager.sh"

            events=()

            read_backup_config() {
                events+=("config:$1")
                max_backups=10
                max_size_gb=10
            }

            backup_single_instance() {
                events+=("backup:$1")
                return 1
            }

            manage_backup_rotation() {
                events+=("rotation:$1")
            }

            if _backup_instance_and_rotate "demo"; then
                echo "Failed backup unexpectedly succeeded"
                exit 1
            fi

            expected_events=(
                "config:demo"
                "backup:demo"
            )

            test "${#events[@]}" -eq "${#expected_events[@]}"

            for index in "${!expected_events[@]}"; do
                test "${events[$index]}" = "${expected_events[$index]}"
            done

            printf "%s\n" "${events[@]}"
        '

    assert_success
    assert_output --partial "config:demo"
    assert_output --partial "backup:demo"
    assert_output --partial "rotation was skipped"
    refute_output --partial "rotation:demo"
}

@test "archive creation failure removes partial files and publishes nothing" {
    base_dir="$BATS_TEST_TMPDIR/manager-base"
    saved_arks_dir="$base_dir/Instance_demo/Saved/SavedArks"

    mkdir -p "$saved_arks_dir"
    printf '%s\n' "world-data" > "$saved_arks_dir/TheIsland_WP.ark"

    run env REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$base_dir" \
        USER_TIMEZONE="UTC" \
        POK_MANAGER_TEST_MODE=1 bash -lc '
            set -e
            source "$REPO_ROOT/POK-manager.sh"

            has_zstd() {
                return 1
            }

            tar() {
                return 1
            }

            if backup_single_instance "demo"; then
                echo "Failed archive creation unexpectedly succeeded"
                exit 1
            fi
            backup_dir="$BASE_DIR/backups/demo"
            published_count="$(find "$backup_dir" -maxdepth 1 -type f -name "demo_backup_*.tar.*" | wc -l)"
            partial_count="$(find "$backup_dir" -maxdepth 1 -type f -name ".*.partial.tar.*" | wc -l)"

            test "$published_count" -eq 0
            test "$partial_count" -eq 0

            printf "published=%s partial=%s\n" "$published_count" "$partial_count"
        '

    assert_success
    assert_output --partial "Failed to create backup archive"
    assert_output --partial "published=0 partial=0"
}

@test "all-instance backup continues after a failure and returns failure" {
    run env REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/manager-base" \
        POK_MANAGER_TEST_MODE=1 bash -lc '
            set -e
            source "$REPO_ROOT/POK-manager.sh"

            events=()

            list_instances() {
                printf "%s\n" "broken" "healthy"
            }

            _backup_instance_and_rotate() {
                events+=("backup:$1")

                if [ "$1" = "broken" ]; then
                    return 1
                fi

                return 0
            }

            adjust_ownership_and_permissions() {
                events+=("ownership:$1")
            }

            if backup_instance "-all"; then
                echo "All-instances backup unexpectedly succeeded"
                exit 1
            fi

            printf "%s\n" "${events[@]}"
            echo "result=failed"
        '

    assert_success
    assert_output --partial "backup:broken"
    assert_output --partial "backup:healthy"
    assert_output --partial "ownership:"
    assert_output --partial "result=failed"
}

@test "validation failure removes partial files and publishes nothing" {
    base_dir="$BATS_TEST_TMPDIR/manager-base"
    saved_arks_dir="$base_dir/Instance_demo/Saved/SavedArks"
    config_dir="$base_dir/Instance_demo/Saved/Config/WindowsServer"

    mkdir -p "$saved_arks_dir" "$config_dir"
    printf '%s\n' "world-data" > "$saved_arks_dir/TheIsland_WP.ark"
    printf '%s\n' "[ServerSettings]" > "$config_dir/GameUserSettings.ini"

    run env REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$base_dir" \
        USER_TIMEZONE="UTC" \
        POK_MANAGER_TEST_MODE=1 bash -lc '
            set -e
            source "$REPO_ROOT/POK-manager.sh"

            has_zstd() {
                return 1
            }

            _backup_archive_is_valid() {
                return 1
            }

            if backup_single_instance "demo"; then
                echo "Invalid archive unexpectedly succeeded"
                exit 1
            fi

            backup_dir="$BASE_DIR/backups/demo"
            published_count="$(find "$backup_dir" -maxdepth 1 -type f -name "demo_backup_*.tar.*" | wc -l)"
            partial_count="$(find "$backup_dir" -maxdepth 1 -type f -name ".*.partial.tar.*" | wc -l)"

            test "$published_count" -eq 0
            test "$partial_count" -eq 0

            printf "published=%s partial=%s\n" "$published_count" "$partial_count"
        '

    assert_success
    assert_output --partial "Backup archive validation failed"
    assert_output --partial "published=0 partial=0"
}
