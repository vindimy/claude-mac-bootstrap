#!/bin/bash
# shellcheck disable=SC2034
# Managed MCP servers — the roster dotfiles/mcp-servers.conf applied to every
# installed agent CLI (Claude Code, Codex, Gemini CLI) in user scope through
# the CLI's own `mcp add`, so the servers are available in the terminal and in
# the agents' VS Code extensions alike. Engine in lib/mcp.sh; this file is the
# unit plus the formulas the rosters need: github-mcp-server for the roster's
# github entry and uv (uvx) for the per-project catalogue's aws entry
# (dotfiles/mcp-projects.conf, enabled per project with bin/mcp-project.sh —
# nothing from the catalogue is added globally).
# The id sorts after claude-code, codex and gemini-cli (apps/*.sh load
# alphabetically), so a fresh machine gets its servers on the first run.
APP_NAME="MCP servers (context7, GitHub; per-project catalogue)"
APP_CATEGORY="AI"
APP_NOTE="Servers are added per agent in user scope; agents not installed yet are picked up on the next update. The github server takes its token from 'gh auth token' — run 'gh auth login' once. Azure, AWS, gcloud, GitLab and Playwright are per-project: 'mcp-project.sh add <name>' inside a project (see docs/mcp.md). MCP tools add to Claude Code's per-turn payload: run claude-context-audit.sh after roster changes."

MCP_SERVERS_FORMULAS="github-mcp-server uv"

mcp_servers_install() {
  local f
  for f in $MCP_SERVERS_FORMULAS; do
    formula_install "$f" || return 1
  done
  mcp_apply
}

mcp_servers_update() {
  local f
  for f in $MCP_SERVERS_FORMULAS; do
    formula_update "$f" || return 1
  done
  mcp_apply
}

# keep and zap are the same: the servers are removed from every agent's
# config either way; nothing else is written. Project-scope entries made with
# mcp-project.sh live in each project's own files and are not touched.
mcp_servers_uninstall() {
  local f rc=0
  mcp_remove_all || rc=1
  for f in $MCP_SERVERS_FORMULAS; do
    formula_uninstall "$f" || rc=1
  done
  return "$rc"
}

mcp_servers_installed() {
  local f
  for f in $MCP_SERVERS_FORMULAS; do
    formula_installed "$f" || return 1
  done
}
