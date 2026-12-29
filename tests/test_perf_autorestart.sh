#!/bin/bash
# The performance unit turns on "Start up automatically after a power failure"
# (pmset autorestart) on Macs that have it, and leaves Macs without it alone.
. "$(dirname "$0")/lib.sh"
setup_sandbox

FAKE_BIN="$SANDBOX/bin"
mkdir -p "$FAKE_BIN"
export FAKE_PMSET_LOG="$SANDBOX/pmset.log"
export FAKE_PMSET_CAP="$SANDBOX/pmset-cap"
export FAKE_PMSET_CUSTOM="$SANDBOX/pmset-custom"
: >"$FAKE_PMSET_LOG"

cat >"$FAKE_BIN/sudo" <<'EOF'
#!/bin/bash
exec "$@"
EOF
cat >"$FAKE_BIN/pmset" <<'EOF'
#!/bin/bash
case "$1 $2" in
  "-g cap") cat "$FAKE_PMSET_CAP" ;;
  "-g custom") cat "$FAKE_PMSET_CUSTOM" ;;
  *) printf '%s\n' "$*" >>"$FAKE_PMSET_LOG" ;;
esac
EOF
chmod +x "$FAKE_BIN/sudo" "$FAKE_BIN/pmset"
export PATH="$FAKE_BIN:$PATH"

load_libs
# shellcheck source=/dev/null
. "$REPO_ROOT/apps/performance.sh"

# ---- Desktop (Mac mini): AC only, autorestart supported ----------------------
printf 'Capabilities for AC Power:\n displaysleep\n disksleep\n sleep\n autorestart\n powernap\n' >"$FAKE_PMSET_CAP"
printf 'AC Power:\n sleep                0\n disksleep            0\n powernap             0\n autorestart          0\n' >"$FAKE_PMSET_CUSTOM"

assert_fail "desktop with autorestart 0 is not compliant" perf_power_ok
assert_ok "desktop apply succeeds" perf_power_apply
assert_contains "$(cat "$FAKE_PMSET_LOG")" "-c autorestart 1" "apply turns autorestart on"

printf 'AC Power:\n sleep                0\n disksleep            0\n powernap             0\n autorestart          1\n' >"$FAKE_PMSET_CUSTOM"
assert_ok "desktop with autorestart 1 is compliant" perf_power_ok

: >"$FAKE_PMSET_LOG"
perf_power_revert
assert_contains "$(cat "$FAKE_PMSET_LOG")" "-c autorestart 0" "zap restores autorestart off"

# ---- Laptop (MacBook Air): no autorestart capability -------------------------
printf 'Capabilities for Battery Power:\n displaysleep\n disksleep\n sleep\n powernap\n' >"$FAKE_PMSET_CAP"
printf 'Battery Power:\n sleep                1\n disksleep            0\nAC Power:\n sleep                0\n disksleep            0\n powernap             0\n' >"$FAKE_PMSET_CUSTOM"

: >"$FAKE_PMSET_LOG"
assert_ok "laptop apply succeeds" perf_power_apply
assert_not_contains "$(cat "$FAKE_PMSET_LOG")" "autorestart" "laptop apply skips autorestart"
assert_ok "laptop without autorestart is compliant" perf_power_ok
: >"$FAKE_PMSET_LOG"
perf_power_revert
assert_not_contains "$(cat "$FAKE_PMSET_LOG")" "autorestart" "laptop zap skips autorestart"

finish
