#!/bin/bash
. "$(dirname "$0")/lib.sh"
setup_sandbox
load_libs
mcp_log() { cat "$FAKE_MCP_LOG"; }
# The script prefers ~/.local/bin/claude (the native installer's path); point
# the sandbox copy at the fake. gemini and codex fakes are on PATH.
mkdir -p "$HOME/.local/bin"
printf '#!/bin/bash\nexec fake-mcp-cli claude "$@"\n' >"$HOME/.local/bin/claude"
chmod +x "$HOME/.local/bin/claude"
w="$REPO_ROOT/bin/mcp-project.sh"

# ---- the real catalogue: every record is a valid roster record, names are
# unique and never collide with the global roster ----
cat="$REPO_ROOT/dotfiles/mcp-projects.conf"
n=0
while IFS= read -r rec; do
  n=$((n + 1))
  assert_ok "catalogue record valid: $rec" mcp_record_valid "$rec"
done <<RECS
$(grep -v -e '^[[:space:]]*#' -e '^[[:space:]]*$' "$cat")
RECS
assert_eq "6" "$n" "catalogue has 6 servers"
names="$(cut -d'|' -f1 "$cat" | grep -v '^#' | grep .)"
assert_eq "$(printf '%s\n' "$names" | sort -u | wc -l | tr -d ' ')" "$(printf '%s\n' "$names" | wc -l | tr -d ' ')" "catalogue names unique"
for name in $names; do
  assert_fail "catalogue name '$name' not in the global roster" grep -q "^$name|" "$REPO_ROOT/dotfiles/mcp-servers.conf"
done
assert_contains "$names" "azure" "azure catalogued"
assert_contains "$names" "aws" "aws catalogued"
assert_contains "$(grep '^aws|' "$cat")" "uvx mcp-proxy-for-aws@" "aws runs the pinned official proxy"
assert_contains "$(grep '^azure|' "$cat")" "--mode namespace" "azure starts in namespace mode"

# ---- list ----
out="$("$w" list)"
assert_contains "$out" "azure" "list shows azure"
assert_contains "$out" "https://knowledge-mcp.global.api.aws" "list shows the target"

# ---- add/remove against a sandbox catalogue ----
export MCP_PROJECT_CATALOGUE="$SANDBOX/catalogue.conf"
printf '# c\n\nazure|stdio|npx -y @azure/mcp@latest server start --mode namespace\nknow|http|https://example.test/mcp\nhome|stdio|~/.local/bin/x.sh --flag\n' >"$MCP_PROJECT_CATALOGUE"
: >"$FAKE_MCP_LOG"
out="$("$w" add azure 2>&1)"; rc=$?
assert_eq "0" "$rc" "add stdio -> rc 0"
assert_contains "$(mcp_log)" "claude mcp add -s project azure -- npx -y @azure/mcp@latest server start --mode namespace" "claude project stdio shape"
assert_contains "$(mcp_log)" "gemini mcp add -s project azure npx -y @azure/mcp@latest server start --mode namespace" "gemini project stdio shape (no --)"
assert_not_contains "$(mcp_log)" "codex mcp add" "codex is never written to"
assert_contains "$out" "[mcp_servers.azure]" "codex block printed"
assert_contains "$out" 'command = "npx"' "codex block command"
assert_contains "$out" 'args = ["-y", "@azure/mcp@latest", "server", "start", "--mode", "namespace"]' "codex block args"
assert_ok "claude has azure" mcp_agent_has claude azure
assert_ok "gemini has azure" mcp_agent_has gemini azure

: >"$FAKE_MCP_LOG"
out="$("$w" add know 2>&1)"
assert_contains "$(mcp_log)" "claude mcp add -s project --transport http know https://example.test/mcp" "claude project http shape"
assert_contains "$(mcp_log)" "gemini mcp add -s project -t http know https://example.test/mcp" "gemini project http shape"
assert_contains "$out" 'url = "https://example.test/mcp"' "codex block url"

: >"$FAKE_MCP_LOG"
"$w" add home >/dev/null 2>&1
# shellcheck disable=SC2088  # the label text is a literal string, not an expansion
assert_contains "$(mcp_log)" "gemini mcp add -s project home $HOME/.local/bin/x.sh --flag" "~/ expanded"

: >"$FAKE_MCP_LOG"
out="$("$w" add azure know 2>&1)"; rc=$?
assert_eq "0" "$rc" "several names -> rc 0"
assert_eq "4" "$(grep -c 'mcp add' "$FAKE_MCP_LOG")" "one add per agent per name"

: >"$FAKE_MCP_LOG"
out="$("$w" remove azure 2>&1)"; rc=$?
assert_eq "0" "$rc" "remove -> rc 0"
assert_contains "$(mcp_log)" "claude mcp remove -s project azure" "claude project remove shape"
assert_contains "$(mcp_log)" "gemini mcp remove -s project azure" "gemini project remove shape"
assert_contains "$out" "codex" "codex removal hint"
assert_fail "claude azure gone" mcp_agent_has claude azure

# ---- errors ----
out="$("$w" add nosuch 2>&1)"; rc=$?
assert_eq "1" "$rc" "unknown name -> rc 1"
assert_contains "$out" "not in the catalogue" "unknown name -> hint"
: >"$FAKE_MCP_LOG"
out="$("$w" add nosuch know 2>&1)"; rc=$?
assert_eq "1" "$rc" "one unknown among several -> rc 1"
assert_contains "$(mcp_log)" "claude mcp add -s project --transport http know" "the known one is still added"
out="$("$w" add 2>&1)"; rc=$?
assert_eq "2" "$rc" "add without names -> usage, rc 2"
out="$("$w" 2>&1)"; rc=$?
assert_eq "2" "$rc" "no command -> usage, rc 2"
assert_contains "$out" "Usage:" "usage text"
out="$("$w" help)"; rc=$?
assert_eq "0" "$rc" "help -> rc 0"
: >"$FAKE_MCP_LOG"
out="$(FAKE_MCP_FAIL=1 "$w" add know 2>&1)"; rc=$?
assert_eq "1" "$rc" "agent add failure -> rc 1"
assert_contains "$out" "could not add 'know'" "agent add failure named"
out="$(MCP_PROJECT_CATALOGUE="$SANDBOX/missing.conf" "$w" list 2>&1)"; rc=$?
assert_eq "1" "$rc" "missing catalogue -> rc 1"

# no agent installed at all
rm -f "$HOME/.local/bin/claude"
out="$(PATH="$SANDBOX/empty-bin:/usr/bin:/bin" "$w" add know 2>&1)"; rc=$?
assert_eq "1" "$rc" "no agent CLIs -> rc 1"
assert_contains "$out" "no agent CLI found" "no agent CLIs -> message"
finish
