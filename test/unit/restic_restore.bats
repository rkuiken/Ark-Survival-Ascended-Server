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