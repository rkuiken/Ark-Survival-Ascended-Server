#!/usr/bin/env bats

load '../test_helper/bats-support/load.bash'
load '../test_helper/bats-assert/load.bash'
load '../test_helper/project.bash'

@test "restic restore rejects a missing source instance" {
    run env \
        REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/missing-source" \
        bash -lc '
            source "$REPO_ROOT/scripts/restic_restore.sh"
            restic_restore_validate_targets "" "restored" "latest"
        '
    
    assert_failure
    assert_output --partial "Restic restore error: source instance is required."
}

@test "restic restore rejects a missing target instance" {
    run env \
        REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/missing-target" \
        bash -lc '
            mkdir -p "$BASE_DIR/Instance_demo"
            source "$REPO_ROOT/scripts/restic_restore.sh"
            restic_restore_validate_targets "demo" "restored" "latest"
        '
    
    assert_failure
    assert_output --partial "Restic restore error: target instance does not exist: restored"
}

@test "restic restore rejects an invalid source instance name" {
    run env \
        REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/invalid-source" \
        bash -lc '
            source "$REPO_ROOT/scripts/restic_restore.sh"
            restic_restore_validate_targets "../demo" "restored" "latest"
        '

    assert_failure
    assert_output --partial "Restic restore error: invalid source instance name: ../demo"
}

@test "restic restore rejects an invalid target instance name" {
    run env \
        REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/invalid-target" \
        bash -lc '
            mkdir -p "$BASE_DIR/Instance_demo"
            source "$REPO_ROOT/scripts/restic_restore.sh"
            restic_restore_validate_targets "demo" "../restored" "latest"
        '

    assert_failure
    assert_output --partial "Restic restore error: invalid target instance name: ../restored"
}

@test "restic restore rejects a target without a compose file" {
    run env \
        REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/missing-compose" \
        bash -lc '
            mkdir -p \
                "$BASE_DIR/Instance_demo" \
                "$BASE_DIR/Instance_restored"
            
            source "$REPO_ROOT/scripts/restic_restore.sh"
            restic_restore_validate_targets "demo" "restored" "latest"
        '

    assert_failure
    assert_output --partial "Restic restore error: target instance compose file was not found."
}

@test "restic restore rejects a missing configuration file" {
    run env \
        REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/missing-config" \
        bash -lc '
            source "$REPO_ROOT/scripts/restic_restore.sh"
            restic_restore_load_config
        '

    assert_failure
    assert_output --partial "Restic restore error: configuration file is not readable:"
}

@test "restic restore rejects a missing Restic password file" {
    run env \
        REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/missing-password" \
        bash -lc '
            config_dir="$BASE_DIR/config/POK-manager"
            mkdir -p "$config_dir"

            cat > "$config_dir/restic.conf" <<EOF
RESTIC_REPOSITORY=sftp:ark-backup-nas:ARK-Restic/ark-server-RESTIC_REPOSITORY
RESTIC_PASSWORD_FILE=$BASE_DIR/missing-password
EOF

            source "$REPO_ROOT/scripts/restic_restore.sh"
            restic_restore_load_config
        '

    assert_failure
    assert_output --partial "Restic restore error: RESTIC_PASSWORD_FILE is missing or unreadable." 
}

@test "restic restore accepts valid source and target instance" {
    run env \
        REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/valid-targets" \
        bash -lc '
            mkdir -p \
                "$BASE_DIR/Instance_demo/Saved/SavedArks" \
                "$BASE_DIR/Instance_demo/Saved/Config/WindowsServer" \
                "$BASE_DIR/Instance_restored"
            
            touch "$BASE_DIR/Instance_restored/docker-compose-restored.yaml"

            source "$REPO_ROOT/scripts/restic_restore.sh"
            restic_restore_validate_targets "demo" "restored" "latest"

            echo "restore targets validated"
        '

    assert_success
    assert_output --partial "restore targets validated"
}

 @test "restic restore rejects configuration without repository" {
    run env \
        REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/missing-repository" \
        bash -lc '
            config_dir="$BASE_DIR/config/POK-manager"
            password_file="$BASE_DIR/restic-password"

            mkdir -p "$config_dir"
            printf "test-password\n" > "$password_file"

            cat > "$config_dir/restic.conf" <<EOF
RESTIC_PASSWORD_FILE=$password_file
EOF
            source "$REPO_ROOT/scripts/restic_restore.sh"
            restic_restore_load_config
        '

    assert_failure
    assert_output --partial "Restic restore error: RESTIC_REPOSITORY is not configured."
 }

 @test "restic restore rejects a source directory that does not exist" {
    run env \
        REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/missing-source-directory" \
        bash -lc '
            mkdir -p "$BASE_DIR/Instance_restored"
            touch "$BASE_DIR/Instance_restored/docker-compose-restored.yaml"

            source "$REPO_ROOT/scripts/restic_restore.sh"
            restic_restore_validate_targets "demo" "restored" "latest"
        '

    assert_failure
    assert_output --partial "Restic restore error: source instance does not exist: demo"
 }

 @test "restic restore defaults to latest with an empty snapshot" {
    run env \
        REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/empty-snapshot" \
        bash -lc '

            set -echo

            config_dir = "$BASE_DIR/config/POK-manager"
            fake_bin="$BASE_DIR/fake-bin"
            password_file="$BASE_DIR/restic-password"

            mkdir -p "$config_dir"
            mkdir -p "$fake_bin"
            mkdir -p "$BASE_DIR/Instance_demo"
            mkdir -p "$BASE_DIR/Instance_restored"
            
            touch "$BASE_DIR/Instance_restored/docker-compose-restored.yaml"
            printf "test-password\n" > $password_file"

            cat > $config_dir/restic_conf" <<EOF
RESTIC_REPOSITORY=test-repository
RESTIC_PASSWORD_FILE=$password_file
EOF

            cat < $fake_bin/restic" <<'EOF'
#!/usr/bin/env bash
printf "%s\n" "$@" > "$RESTIC_ARGUMENT_LOG"
EOF

            chmod +x "$fake_bin/restic"

            export PATH="$fake_bin:$PATH"
            export RESTIC_ARGUMENT_LOG="$BASE_DIR/restic-arguments.log"

            source "$REPO_ROOT/scripts/restic_restore.sh"
            
            # Omit the snapshot argument
            restic_restore_stage demo restored

            cat "$RESTIC_ARGUMENT_LOG"
        '

    assert_success
    assert_output --partial "restore"
    assert_output --partial "latest"
 }

 @test "restic restore accepts a yml compose file" {
    run env \
        REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/yml-compose" \
        bash -lc '
            mkdir -p "$BASE_DIR/Instance_demo"
            mkdir -p "$BASE_DIR/Instance_restored"
            touch "$BASE_DIR/Instance_restored/docker-compose-restored.yml"

            source "$REPO_ROOT/scripts/restic_restore.sh"
            restic_restore_validate_targets "demo" "restored" "snapshot-1"

            echo "yml compose accepted"
        '

    assert_success
    assert_output --partial "yml compose accepted"
 }

 @test "restic restore validates pagination arguments" {
    run env \
        REPO_ROOT="$PROJECT_ROOT" \
        bash -lc '
            source "$REPO_ROOT/scripts/restic_restore.sh"
            restic_restore_list_source_page -1 10
            exit $?
        '

    assert_failure
    assert_output --partial "Restic restore error: page must be a non-negative integer."

    run env \ 
        REPO_ROOT="$PROJECT_ROOT" \
        bash -lc '
            source "$REPO_ROOT/scripts/restic_restore.sh"
            restic_restore_list_source_page 0 0
            exit $?
        '

        assert_failure
        assert_output --partial "Restic restore error: page size must be a positive integer."
 }

 @test "restic restore paginates source instances" {
    run env \
        REPO_ROOT="$PROJECT_ROOT" \
        bash -lc '
            source "$REPO_ROOT/scripts/restic_restore.sh"

            restic_restore_list_sources() {
                printf "alpha\nbeta\ngamma\n"
            }

            restic_restore_list_source_page 0 2
            restic_restore_list_source_page 1 2
        '

    assert_success
    assert_output --partial "1) alpha"
    assert_output --partial "2) beta"
    assert_output --partial "m) more"
    assert_output --partial "3) gamma"
 }