#!/bin/bash
# Homebrew's default ask mode stops install/reinstall/upgrade at "Do you want
# to proceed?"; every brew call the bootstrap makes must skip that prompt.
. "$(dirname "$0")/lib.sh"
setup_sandbox
unset HOMEBREW_NO_ASK

assert_fail "fake brew models ask mode" brew install foo

load_libs
assert_eq "1" "$(/bin/bash -c 'printf %s "${HOMEBREW_NO_ASK:-}"')" "common.sh exports HOMEBREW_NO_ASK to children"
assert_ok "formula install runs unattended" formula_install foo
mkdir -p "$FAKE_BREW_CASKROOM/foo" # fake brew answers `list` from here
FAKE_BREW_OUTDATED=foo assert_ok "formula upgrade runs unattended" formula_update foo
assert_contains "$(cat "$FAKE_BREW_LOG")" "upgrade --formula foo" "upgrade reached brew"

# bin/socks-proxy.sh runs standalone (no common.sh) and hides brew's output,
# so a prompt there would hang silently.
assert_ok "socks-proxy disables ask mode for its brew install" \
  grep -q 'HOMEBREW_NO_ASK=1 brew install privoxy' "$REPO_ROOT/bin/socks-proxy.sh"

finish
