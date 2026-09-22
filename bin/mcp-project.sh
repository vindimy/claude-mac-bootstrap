#!/bin/bash
# Enable a catalogued MCP server in the current project. Reads the per-project
# catalogue dotfiles/mcp-projects.conf (same record format as the managed
# roster) and adds the named servers to the project scope of every installed
# agent that has one: Claude Code (`claude mcp add -s project`, writes
# ./.mcp.json) and Gemini CLI (`gemini mcp add -s project`, writes
# ./.gemini/settings.json). Codex has no project scope, so for it the block to
# paste into ~/.codex/config.toml is printed instead. Run from the project's
# root directory; the catalogue is resolved through this script's real path,
# so the ~/.local/bin symlink works from anywhere. Standalone on purpose: it
# runs outside run.sh and never touches the unit's state file.
set -u

usage() {
  cat <<'USAGE'
Usage: mcp-project.sh list
       mcp-project.sh add NAME...      enable in the current project
       mcp-project.sh remove NAME...   disable in the current project
Catalogue: dotfiles/mcp-projects.conf (override with MCP_PROJECT_CATALOGUE).
USAGE
}

# Real location of this script (follows the ~/.local/bin symlink).
self="$0"
while [ -L "$self" ]; do
  target="$(readlink "$self")"
  case "$target" in
    /*) self="$target" ;;
    *) self="$(dirname "$self")/$target" ;;
  esac
done
REPO_ROOT="$(cd "$(dirname "$self")/.." && pwd)"
CATALOGUE="${MCP_PROJECT_CATALOGUE:-$REPO_ROOT/dotfiles/mcp-projects.conf}"

records() { grep -v -e '^[[:space:]]*#' -e '^[[:space:]]*$' "$CATALOGUE"; }
rec_name()      { printf '%s\n' "$1" | cut -d'|' -f1; }
rec_transport() { printf '%s\n' "$1" | cut -d'|' -f2; }
rec_target() {
  local t
  t="$(printf '%s\n' "$1" | cut -d'|' -f3-)"
  # shellcheck disable=SC2088  # literal "~/" prefix match, not tilde expansion
  case "$t" in
    "~/"*) t="$HOME/${t#\~/}" ;;
  esac
  printf '%s\n' "$t"
}
# Prints the record for a name; rc 1 when the catalogue has no such entry.
rec_for() { records | grep "^$1|" | head -n 1 | grep .; }

claude_cli() {
  if [ -x "$HOME/.local/bin/claude" ]; then printf '%s\n' "$HOME/.local/bin/claude"; return 0; fi
  command -v claude 2>/dev/null
}
gemini_cli() { command -v gemini 2>/dev/null; }

# codex_block record — the ~/.codex/config.toml stanza for a record.
codex_block() {
  local name transport target
  name="$(rec_name "$1")"
  transport="$(rec_transport "$1")"
  target="$(rec_target "$1")"
  printf '[mcp_servers.%s]\n' "$name"
  if [ "$transport" = http ]; then
    printf 'url = "%s"\n' "$target"
  else
    # shellcheck disable=SC2086  # a stdio target is a command line: split on purpose
    set -- $target
    printf 'command = "%s"\n' "$1"
    shift
    printf 'args = ['
    local sep=""
    for a in "$@"; do
      printf '%s"%s"' "$sep" "$a"
      sep=", "
    done
    printf ']\n'
  fi
}

add_one() { # record
  local rec="$1" name transport target cli did=0
  name="$(rec_name "$rec")"
  transport="$(rec_transport "$rec")"
  target="$(rec_target "$rec")"
  if cli="$(claude_cli)"; then
    did=1
    # shellcheck disable=SC2086  # stdio target split on purpose
    case "$transport" in
      http)  "$cli" mcp add -s project --transport http "$name" "$target" ;;
      stdio) "$cli" mcp add -s project "$name" -- $target ;;
    esac || { echo "mcp-project: claude: could not add '$name'" >&2; return 1; }
  fi
  if cli="$(gemini_cli)"; then
    did=1
    # shellcheck disable=SC2086  # stdio target split on purpose
    case "$transport" in
      http)  "$cli" mcp add -s project -t http "$name" "$target" ;;
      stdio) "$cli" mcp add -s project "$name" $target ;;
    esac || { echo "mcp-project: gemini: could not add '$name'" >&2; return 1; }
  fi
  if command -v codex >/dev/null 2>&1; then
    did=1
    echo "mcp-project: codex has no project scope — to enable '$name' user-wide, add to ~/.codex/config.toml:"
    codex_block "$rec"
  fi
  if [ "$did" = 0 ]; then
    echo "mcp-project: no agent CLI found (claude, gemini, codex)" >&2
    return 1
  fi
}

remove_one() { # name
  local name="$1" cli rc=0
  if cli="$(claude_cli)"; then
    "$cli" mcp remove -s project "$name" || { echo "mcp-project: claude: could not remove '$name'" >&2; rc=1; }
  fi
  if cli="$(gemini_cli)"; then
    "$cli" mcp remove -s project "$name" || { echo "mcp-project: gemini: could not remove '$name'" >&2; rc=1; }
  fi
  if command -v codex >/dev/null 2>&1; then
    echo "mcp-project: codex: remove [mcp_servers.$name] from ~/.codex/config.toml by hand (or: codex mcp remove $name)"
  fi
  return "$rc"
}

if [ ! -f "$CATALOGUE" ]; then
  echo "mcp-project: catalogue not found: $CATALOGUE" >&2
  exit 1
fi

cmd="${1:-}"
shift || true
case "$cmd" in
  list)
    printf '%-14s %-6s %s\n' NAME KIND COMMAND-OR-URL
    records | while IFS= read -r rec; do
      printf '%-14s %-6s %s\n' "$(rec_name "$rec")" "$(rec_transport "$rec")" "$(rec_target "$rec")"
    done
    ;;
  add | remove)
    if [ $# -eq 0 ]; then
      usage >&2
      exit 2
    fi
    rc=0
    for name in "$@"; do
      if ! rec="$(rec_for "$name")"; then
        echo "mcp-project: '$name' is not in the catalogue (see: mcp-project.sh list)" >&2
        rc=1
        continue
      fi
      if [ "$cmd" = add ]; then
        add_one "$rec" || rc=1
      else
        remove_one "$name" || rc=1
      fi
    done
    exit "$rc"
    ;;
  -h | --help | help)
    usage
    ;;
  *)
    usage >&2
    exit 2
    ;;
esac
