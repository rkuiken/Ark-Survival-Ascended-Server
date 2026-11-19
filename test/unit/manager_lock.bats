#!/usr/bin/env bats

load '../test_helper/bats-support/load.bash'
load '../test_helper/bats-assert/load.bash'
load '../test_helper/project.bash'

@test "manager lock acquires and releases an instance lock" {
    run env REPO_ROOT="$PROJECT_ROOT" \
        POK_MANAGER_LOCK_DIR="$BATS_TEST_TMPDIR/locks" bash -lc '
            set -e
            source "$REPO_ROOT/scripts/manager_lock.sh"

            manager_lock_acquire "instance-demo"

            test -f "$POK_MANAGER_LOCK_DIR/instance-demo.lock"
            printf "held=%s\n" "${POK_MANAGER_LOCK_SCOPES[*]}"

            manager_lock_release_all

            printf "remaining=%s\n" "${#POK_MANAGER_LOCK_SCOPES[@]}"
            flock -n "$POK_MANAGER_LOCK_DIR/instance-demo.lock" true
        '
    assert_success
    assert_output --partial "held=instance-demo"
    assert_output --partial "remaining=0"
}

@test "manager lock treats repeated acquisition by the same process as successful" {
    run env REPO_ROOT="$PROJECT_ROOT" \
        POK_MANAGER_LOCK_DIR="$BATS_TEST_TMPDIR/locks" bash -lc '
            set -e
            source "$REPO_ROOT/scripts/manager_lock.sh"

            manager_lock_acquire "instance-demo"
            manager_lock_acquire "instance-demo"

            printf "locks=%s\n" "${#POK_MANAGER_LOCK_FDS[@]}"
            manager_lock_release_all
        '

    assert_success
    assert_output --partial "locks=1"

}

@test "manager lock rejects an invalid scope" {
    run env REPO_ROOT="$PROJECT_ROOT" \
        POK_MANAGER_LOCK_DIR="$BATS_TEST_TMPDIR/locks" bash -lc '
            source "$REPO_ROOT/scripts/manager_lock.sh"
            manager_lock_acquire "../invalid"
        '

    assert_failure
    assert_output --partial "Manager lock error: invalid lock scope '../invalid'."
}

@test "manager lock blocks a second process from taking the same scope" {
    run env REPO_ROOT="$PROJECT_ROOT" \
        POK_MANAGER_LOCK_DIR="$BATS_TEST_TMPDIR/locks" bash -lc '
            set -e
            mkdir -p "$POK_MANAGER_LOCK_DIR"

            (
                exec 9>>"$POK_MANAGER_LOCK_DIR/instance-demo.lock"
                flock 9
                touch "$POK_MANAGER_LOCK_DIR/holder-ready"
                sleep 30
            ) &

            holder_pid=$!
            trap "kill $holder_pid 2>/dev/null || true; wait $holder_pid 2>/dev/null || true" EXIT

            for attempt in {1..100}; do
                [ -f "$POK_MANAGER_LOCK_DIR/holder-ready" ] && break
                sleep 0.02
            done

            test -f "$POK_MANAGER_LOCK_DIR/holder-ready"
            source "$REPO_ROOT/scripts/manager_lock.sh"

            if manager_lock_acquire "instance-demo"; then
                echo "Second lock acquisition unexpectedly succeeded."
                exit 1
            fi
        '
    assert_success
    assert_output --partial "Manager operation blocked: lock 'instance-demo' is already held."
}

@test "POK-manager loads the lock helper when BASE_DIR is overridden" {
    run env REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/manager-base" \
        POK_MANAGER_TEST_MODE=1 bash -lc '
            set -e
            source "$REPO_ROOT/POK-manager.sh"

            declare -F manager_lock_acquire >/dev/null
            declare -F manager_lock_release_all >/dev/null

            echo "lock helper loaded"
        '
    assert_success
    assert_output --partial "lock helper loaded"
}

@test "main maps single-instance mutating actions to instance lock scopes" {
    run env REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/manager-base" \
        POK_MANAGER_TEST_MODE=1 bash -lc '
            set -e
            source "$REPO_ROOT/POK-manager.sh"

            actions=(
                -start
                -stop
                -saveworld
                -shutdown
                -restart
                -chat
                -custom
                -backup
                -delete
                -restore
                -clearupdateflag
                -API
            )

            for action in "${actions[@]}"; do
                scope="$(_main_instance_lock_scope_for_action "$action" "demo")"
                printf "%s=%s\n" "$action" "$scope"
            done
        '

    assert_success
    assert_output --partial "-start=instance-demo"
    assert_output --partial "-API=instance-demo"
}

@test "main leaves read-only global and all-instance actions without an instance lock" {
    run env REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/manager-base" \
        POK_MANAGER_TEST_MODE=1 bash -lc '
            set -e
            source "$REPO_ROOT/POK-manager.sh"

            actions=(
                -list
                -status
                -logs
                -version
                -changelog
                -setup
                -create
                -update
                -rollback
                -rename
                -migrate
                -edit
                -fix
            )

            for action in "${actions[@]}"; do
                if _main_instance_lock_scope_for_action "$action" "demo"; then
                    echo "Unexpected instance lock for $action"
                    exit 1
                fi
            done

            if _main_instance_lock_scope_for_action "-start" "-all"; then
                echo "Unexpected instance lock for -all"
                exit 1
            fi

            echo "unscoped actions verified"
        '

    assert_success
    assert_output --partial "unscoped actions verified"
}

@test "manage service lock helper normalizes arguments and acquires global before instance" {
    run env REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/manager-base" \
        POK_MANAGER_TEST_MODE=1 bash -lc '
            set -e
            source "$REPO_ROOT/POK-manager.sh"

            acquired_locks=()
            manager_lock_acquire() {
                local scope="$1"
                local mode="${3:-exclusive}"
                acquired_locks+=("${scope}:${mode}")
            }

            _manage_service_acquire_action_locks "-start" "demo" ""
            _manage_service_acquire_action_locks "-chat" "Server restarting" "demo"
            _manage_service_acquire_action_locks "-custom" "listplayers" "demo"
            _manage_service_acquire_action_locks "-API" "TRUE" "demo"

            expected_locks=(
                "manager-global:shared"
                "instance-demo:exclusive"
                "manager-global:shared"
                "instance-demo:exclusive"
                "manager-global:shared"
                "instance-demo:exclusive"
                "manager-global:shared"
                "instance-demo:exclusive"
            )

            test "${#acquired_locks[@]}" -eq "${#expected_locks[@]}"

            for index in "${!expected_locks[@]}"; do
                if [ "${acquired_locks[$index]}" != "${expected_locks[$index]}" ]; then
                    echo "Unexpected lock at index $index: ${acquired_locks[$index]}"
                    exit 1
                fi
            done

            printf "%s\n" "${acquired_locks[@]}"
        '
    assert_success
    assert_output --partial "manager-global:shared"
    assert_output --partial "instance-demo:exclusive"
}

@test "manage service lock helper skips unscoped actions and propagates instance contention" {
    run env REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/manager-base" \
        POK_MANAGER_TEST_MODE=1 bash -lc '
            set -e
            source "$REPO_ROOT/POK-manager.sh"

            acquisition_calls=()
            manager_lock_acquire() {
                local scope="$1"
                local mode="${3:-exclusive}"

                acquisition_calls+=("${scope}:${mode}")

                if [ "$scope" = "instance-demo" ]; then
                    return 1
                fi

                return 0
            }

            _manage_service_acquire_action_locks "-status" "demo" ""

            if _manage_service_acquire_action_locks "-start" "demo" ""; then
                echo "lock contention was not propagated"
                exit 1
            fi

            printf "%s\n" "${acquisition_calls[@]}"
        '

    assert_success
    assert_output --partial "manager-global:shared"
    assert_output --partial "instance-demo:exclusive"
}

@test "manage_service acquires global and instance locks before dispatch" {
    run env REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/manager-base" \
        POK_MANAGER_TEST_MODE=1 bash -lc '
            set -e
            source "$REPO_ROOT/POK-manager.sh"

            events=()

            get_docker_compose_cmd() {
                :
            }

            manager_lock_acquire() {
                events+=("lock:$1:${3:-exclusive}")
            }

            _manage_service_requires_docker_permissions() {
                return 1
            }

            _manage_service_handle_all_instance_shortcut() {
                return 1
            }

            start_instance() {
                events+=("start:$1:$2")
            }

            manage_service "-start" "demo"

            test "${events[0]}" = "lock:manager-global:shared"
            test "${events[1]}" = "lock:instance-demo:exclusive"
            test "${events[2]}" = "start:demo:promote_single"
            printf "%s\n" "${events[@]}"
        '

    assert_success
    assert_output --partial "lock:manager-global:shared"
    assert_output --partial "lock:instance-demo:exclusive"
    assert_output --partial "start:demo:promote_single"
}

@test "manage_service stops before side effects when the instance lock is blocked" {
    run env REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/manager-base" \
        POK_MANAGER_TEST_MODE=1 bash -lc '
            set -e
            source "$REPO_ROOT/POK-manager.sh"

            side_effects=0

            get_docker_compose_cmd() {
                :
            }

            manager_lock_acquire() {
                if [ "$1" = "instance-demo" ]; then
                    return 1
                fi
                return 0
            }

            _manage_service_requires_docker_permissions() {
                side_effects=$((side_effects + 1))
                return 0
            }

            adjust_docker_permissions() {
                side_effects=$((side_effects + 1))
            }

            _manage_service_handle_all_instance_shortcut() {
                side_effects=$((side_effects + 1))
                return 1
            }

            start_instance() {
                side_effects=$((side_effects + 1))
                echo "start dispatched"
            }

            if manage_service "-start" "demo"; then
                echo "Blocked command unexpectedly succeeded"
                exit 1
            fi

            printf "side effects=%s\n" "$side_effects"
        '

    assert_success
    assert_output --partial "side effects=0"
    refute_output --partial "start dispatched"
}

@test "manager lock rejects an invalid lock mode" {
    run env REPO_ROOT="$PROJECT_ROOT" \
        POK_MANAGER_LOCK_DIR="$BATS_TEST_TMPDIR/locks" bash -lc '
            source "$REPO_ROOT/scripts/manager_lock.sh"
            manager_lock_acquire "manager-global" 0 "invalid"
        '

    assert_failure
    assert_output --partial "Manager lock error: mode must be 'shared' or 'exclusive'."
}

@test "manager lock allows concurrent shared holders and blocks an exclusive holder" {
    run env REPO_ROOT="$PROJECT_ROOT" \
        POK_MANAGER_LOCK_DIR="$BATS_TEST_TMPDIR/locks" bash -lc '
            set -e
            mkdir -p "$POK_MANAGER_LOCK_DIR"

            (
                exec 9>>"$POK_MANAGER_LOCK_DIR/manager-global.lock"
                flock -s 9
                touch "$POK_MANAGER_LOCK_DIR/shared-holder-ready"
                sleep 30
            ) &

            holder_pid=$!
            trap "kill $holder_pid 2>/dev/null || true; wait $holder_pid 2>/dev/null || true" EXIT

            for attempt in {1..100}; do
                [ -f "$POK_MANAGER_LOCK_DIR/shared-holder-ready" ] && break
                sleep 0.02
            done

            test -f "$POK_MANAGER_LOCK_DIR/shared-holder-ready"
            source "$REPO_ROOT/scripts/manager_lock.sh"

            manager_lock_acquire "manager-global" 0 "shared"
            echo "second shared lock acquired"
            manager_lock_release_all

            if manager_lock_acquire "manager-global" 0 "exclusive"; then
                echo "Exclusive lock unexpectedly succeeded"
                exit 1
            fi

            echo "exclusive lock blocked"
        '

    assert_success
    assert_output --partial "second shared lock acquired"
    assert_output --partial "exclusive lock blocked"
}

@test "main assigns shared global locks to single-instance mutations" {
    run env REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/manager-base" \
        POK_MANAGER_TEST_MODE=1 bash -lc '
            set -e
            source "$REPO_ROOT/POK-manager.sh"

            actions=(
                -start
                -stop
                -saveworld
                -shutdown
                -restart
                -chat
                -custom
                -backup
                -delete
                -restore
                -clearupdateflag
                -API
            )

            for action in "${actions[@]}"; do
                mode="$(_main_global_lock_mode_for_action "$action" "demo")"
                if [ "$mode" != "shared" ]; then
                    echo "Unexpected global mode for $action: $mode"
                    exit 1
                fi
            done

            all_mode="$(_main_global_lock_mode_for_action "-start" "-all")"
            empty_mode="$(_main_global_lock_mode_for_action "-backup" "")"

            printf "all=%s empty=%s\n" "$all_mode" "$empty_mode"
        '

    assert_success
    assert_output --partial "all=exclusive empty=exclusive"
}

@test "main assigns exclusive global locks only to shared-resource actions" {
    run env REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/manager-base" \
        POK_MANAGER_TEST_MODE=1 bash -lc '
            set -e
            source "$REPO_ROOT/POK-manager.sh"

            global_actions=(
                -setup
                -create
                -rollback
                -update
                -fix
                -rename
                -edit
                -beta
                -stable
                -upgrade
                -migrate
                -force-restore
                -emergency-restore
                -api-recovery
            )

            for action in "${global_actions[@]}"; do
                mode="$(_main_global_lock_mode_for_action "$action" "demo")"
                if [ "$mode" != "exclusive" ]; then
                    echo "Unexpected global mode for $action: $mode"
                    exit 1
                fi
            done

            read_only_actions=(
                -list
                -status
                -logs
                -version
                -changelog
                -validate_update
            )

            for action in "${read_only_actions[@]}"; do
                if _main_global_lock_mode_for_action "$action" "demo"; then
                    echo "Unexpected global lock for $action"
                    exit 1
                fi
            done

            echo "global and read-only actions verified"
        '

    assert_success
    assert_output --partial "global and read-only actions verified"
}

@test "global action lock helper acquires classified modes and skips read-only actions" {
    run env REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/manager-base" \
        POK_MANAGER_TEST_MODE=1 bash -lc '
            set -e
            source "$REPO_ROOT/POK-manager.sh"

            acquired_locks=()
            manager_lock_acquire() {
                acquired_locks+=("$1:${3:-exclusive}")
            }

            _main_acquire_global_lock_for_action "-start" "demo"
            _main_acquire_global_lock_for_action "-update" ""
            _main_acquire_global_lock_for_action "-status" "demo"

            test "${#acquired_locks[@]}" -eq 2
            test "${#acquired_locks[0]}" = "manager-global:shared"
            test "${#acquired_locks[1]}" = "manager-global:exclusive"

            printf "%s\n" "${acquired_locks[@]}"
        '
    assert_success
    assert_output --partial "manager-global:shared"
    assert_output --partial "manager-global:exclusive"
}

@test "meta actions lock before mutation and leave version unlocked" {
    run env REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/manager-base" \
        POK_MANAGER_TEST_MODE=1 bash -lc '
            set -e
            source "$REPO_ROOT/POK-manager.sh"

            events=()

            _main_acquire_global_lock_for_action() {
                events+=("lock:$1")

                if [ "$1" = "-upgrade" ]; then
                    return 1
                fi

                return 0
            }

            set_beta_mode() {
                events+=("beta:$1")
            }
            upgrade_pok_manager() {
                events+=("mutation:upgrade")
            }
            display_version() {
                events+=("version")
            }

            _main_handle_meta_action "-beta"

            if _main_handle_meta_action "-upgrade"; then
                echo "Blocked upgrade unexpectedly ran"
                exit 1
            fi

            _main_handle_meta_action "-version"

            expected_events=(
                "lock:-beta"
                "beta:beta"
                "lock:-upgrade"
                "version"
            )

            test "${#events[@]}" -eq "${#expected_events[@]}"

            for index in "${!expected_events[@]}"; do
                test "${events[$index]}" = "${expected_events[$index]}"
            done

            printf "%s\n" "${events[@]}"
        '

    assert_success
    assert_output --partial "lock:-beta"
    assert_output --partial "beta:beta"
    assert_output --partial "lock:-upgrade"
    assert_output --partial "version"
    refute_output --partial "mutation:upgrade"
}

@test "immediate actions lock before mutation and leave validation unlocked" {
    run env REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/manager-base" \
        POK_MANAGER_TEST_MODE=1 bash -lc '
            set -e
            source "$REPO_ROOT/POK-manager.sh"

            events=()

            _main_acquire_global_lock_for_action() {
                events+=("lock:$1")

                if [ "$1" = "-api-recovery" ]; then
                    return 1
                fi

                return 0
            }

            force_restore_from_backup() {
                events+=("mutation:force-restore")
            }

            handle_api_recovery() {
                events+=("mutation:api-recovery")
            }

            _main_handle_immediate_action "-force-restore"

            if _main_handle_immediate_action "-api-recovery"; then
                echo "Blocked API recovery unexpectedly ran"
                exit 1
            fi

            _main_handle_immediate_action "-validate_update"

            expected_events=(
                "lock:-force-restore"
                "mutation:force-restore"
                "lock:-api-recovery"
            )

            test "${#events[@]}" -eq "${#expected_events[@]}"

            for index in "${!expected_events[@]}"; do
                test "${events[$index]}" = "${expected_events[$index]}"
            done

            printf "%s\n" "${events[@]}"
        '

    assert_success
    assert_output --partial "lock:-force-restore"
    assert_output --partial "mutation:force-restore"
    assert_output --partial "lock:-api-recovery"
    refute_output --partial "mutation:api-recovery"
    refute_output --partial "lock:-validate_update"
}

@test "emergency restore stops before replacement when the global lock is blocked" {
    run env REPO_ROOT="$PROJECT_ROOT" \
        BASE_DIR="$BATS_TEST_TMPDIR/manager-base" \
        POK_MANAGER_TEST_MODE=1 bash -lc '
            set -e
            source "$REPO_ROOT/POK-manager.sh"

            events=()

            _main_acquire_global_lock_for_action() {
                events+=("lock:$1")
                return 1
            }

            cp() {
                events+=("mutation:copy")
            }

            chmod() {
                events+=("mutation:chmod")
            }

            if _main_handle_emergency_restore "-emergency-restore"; then
                echo "Blocked emergency restore unexpectedly ran"
                exit 1
            fi

            if _main_handle_emergency_restore "-status"; then
                echo "Non-emergency action was unexpectedly handled"
                exit 1
            fi

            test "${#events[@]}" -eq 1
            test "${events[0]}" = "lock:-emergency-restore"

            printf "%s\n" "${events[@]}"
        '

    assert_success
    assert_output --partial "lock:-emergency-restore"
    refute_output --partial "mutation:copy"
    refute_output --partial "mutation:chmod"
    refute_output --partial "Emergency restore requested"
}