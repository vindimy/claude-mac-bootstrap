# MCP servers

Every MCP server an agent on this machine can reach, where it is configured,
and what it needs. Two files in the repo drive it:

- `dotfiles/mcp-servers.conf` — the **global roster**. The `mcp-servers` unit
  applies it to Claude Code, Codex and Gemini CLI in user scope, so these
  servers are in every project and every VS Code agent extension.
- `dotfiles/mcp-projects.conf` — the **per-project catalogue**. Nothing in it
  is added globally. `mcp-project.sh add <name>` enables an entry in the
  project you run it from.

The split is deliberate: every global server's tool definitions ride along in
each Claude Code turn (see the [context audit](../README.md#claude-code-context-audit)),
so a server only some projects need stays per-project.

## Inventory

| Name | Scope | Transport | Needs | Notes |
|---|---|---|---|---|
| `context7` | global | stdio, `npx -y @upstash/context7-mcp` | Node | Library docs lookup. No account. 2 tools |
| `github` | global | stdio, `~/.local/bin/github-mcp.sh` | `gh auth login`; `github-mcp-server` formula (installed by the unit) | Token taken from `gh auth token` at launch, nothing stored in agent configs. Toolsets limited to `repos,issues,pull_requests`; widen in `bin/github-mcp.sh` |
| `plugin:cloudflare:cloudflare` | global, Claude Code only | http, `https://mcp.cloudflare.com/mcp` | OAuth: `/mcp` → select it → approve in the browser | Bundled by the `cloudflare` plugin (`claude-plugins` unit). Shows "Needs authentication" until authorised once per machine |
| `plugin:context-mode:context-mode` | global, Claude Code only | stdio, node | nothing | Bundled by the `context-mode` plugin. Seven of its rarely used tools are denied in `dotfiles/.claude/settings.json` to keep the payload small |
| `azure` | per-project | stdio, `npx -y @azure/mcp@latest server start --mode namespace` | `az login` (cloud-clis unit); Node LTS | Official Azure MCP Server. Namespace mode exposes one tool per Azure service instead of hundreds; see tuning below |
| `aws` | per-project | stdio, `uvx mcp-proxy-for-aws@1.7.0 https://aws-mcp.us-east-1.api.aws/mcp` | `aws configure` or `aws login` (cloud-clis unit); `uv` formula (installed by the unit) | Official managed AWS MCP Server, reached through AWS's stdio proxy. Executes AWS calls server-side under your IAM identity; CloudTrail logs them. Replaces the deprecated `awslabs.aws-api-mcp-server` |
| `aws-knowledge` | per-project | http, `https://knowledge-mcp.global.api.aws` | nothing (rate-limited) | AWS documentation, regional availability, AWS agent skills. 5 tools, no account |
| `gcloud` | per-project | stdio, `npx -y @google-cloud/gcloud-mcp` | `gcloud init` / `gcloud auth login` (cloud-clis unit); Node 20+ | Google's gcloud MCP server (preview). One tool, `run_gcloud_command`; interactive and arbitrary-input gcloud commands are blocked by the server |
| `gitlab` | per-project | http, `https://gitlab.com/api/v4/mcp` | OAuth: `/mcp` → select it → approve in the browser | GitLab's own server (beta). Issues, merge requests, pipelines, repository files. For a self-managed instance change the host after adding (see below) |
| `playwright` | per-project | stdio, `npx -y @playwright/mcp@latest` | Node; a Chromium-family browser (Chrome unit is enough) | Drives a real browser through the accessibility tree: check a page, fill a form, take a screenshot |

claude.ai connectors are switched off in the managed settings
(`disableClaudeAiConnectors: true`), so nothing arrives that way.

## Enabling a server in a project

From the project's root directory:

```sh
mcp-project.sh list                 # the catalogue
mcp-project.sh add azure aws        # enable one or more
mcp-project.sh remove azure         # disable again
```

What it does per agent:

- **Claude Code** — `claude mcp add -s project`, which writes `.mcp.json` in
  the project root. Claude Code asks once per project before it uses servers
  from that file (the prompt is skipped in `claude -p`, headless and
  `bypassPermissions` sessions); `claude mcp reset-project-choices` clears the
  answer. Commit `.mcp.json` if the team should share it, otherwise add it
  to `.gitignore`.
- **Gemini CLI** — `gemini mcp add -s project`, which writes
  `.gemini/settings.json`. Mark the folder trusted first (Gemini asks on its
  first launch there): in an untrusted folder Gemini ignores the workspace
  file, so each `add` overwrites the previous entry and `remove` reports the
  server as not found. It also never starts MCP servers, user-level ones
  included, in an untrusted folder.
- **Codex** — no project scope exists, so the script prints the
  `[mcp_servers.<name>]` block to paste into `~/.codex/config.toml`. That
  enables it in every Codex project; `codex mcp remove <name>` undoes it.

Verify with `claude mcp list`, `gemini mcp list`, `codex mcp list`, or `/mcp`
inside a session. A freshly added `.mcp.json` server shows as
`Pending approval (run claude to approve)` until you start `claude` in the
project once and accept it. Editing a catalogue line does not change projects that
already added the server; run `remove` then `add` there.

## Per-server notes

### azure

- Sign in with `az login` first; the server uses the Azure CLI's credentials
  (DefaultAzureCredential). What it can do is exactly what your RBAC allows,
  so an autonomous session can delete things you can delete.
- `@azure/mcp@latest` resolves to the 3.0 beta line (3.0.0-beta.45 on
  2026-09-22, the package's `latest` tag). Pin `@azure/mcp@<version>` in the
  catalogue if a beta misbehaves.
- `--mode namespace` (the catalogue default, and the server's own default)
  exposes one tool per Azure service and lets the model pick the operation
  inside it. `--mode all`
  exposes every operation as its own tool, hundreds of them; `--mode single`
  collapses everything into one tool.
- To narrow further, edit the `args` in the project's `.mcp.json` after
  adding: `--namespace storage --namespace keyvault --mode all` limits it to
  those services, `--read-only` drops every write operation (works in all
  modes).

### aws

- Credentials come from the local AWS credential chain (`aws configure`,
  `aws configure sso` or `aws login`), so IAM policies are the real access
  control. The catalogue talks to the `us-east-1` endpoint; that is where the
  MCP server runs, not where your operations go.
- Default operation region is `us-east-1`. Append `--metadata AWS_REGION=eu-west-1`
  to the `args` in `.mcp.json` to change it, `--profile <name>` to pick a
  credential profile, `--read-only` to block mutations.
- The proxy version is pinned (`mcp-proxy-for-aws@1.7.0`) on AWS's advice;
  bump the pin in `dotfiles/mcp-projects.conf` when upgrading. `uvx` comes
  from the `uv` formula the `mcp-servers` unit installs.

### aws-knowledge

No sign-in. Useful even without an AWS account for documentation and
regional-availability questions. Rate-limited by AWS.

### gcloud

Needs the `gcloud` CLI (cloud-clis unit) signed in with `gcloud init`. The
server refuses commands that would open an interactive session or run
arbitrary input. Google labels it preview.

### gitlab

- After adding, authorise from inside a session: `/mcp`, pick `gitlab`,
  approve in the browser. GitLab registers an OAuth application dynamically
  the first time; dynamic registration is rate-limited per IP, which matters
  behind a shared VPN egress.
- Self-managed instance: edit the URL in `.mcp.json` to
  `https://<host>/api/v4/mcp`.
- GitLab tool names have no prefix; if they collide with the global `github`
  server's names, add the header
  `X-Gitlab-Mcp-Server-Tool-Name-Prefix: gitlab_` to the entry.

### playwright

Launches a browser on first use. Run it only in projects where the agent
should be able to browse; a browsing agent can reach anything your browser
session can.

## Context cost

- Global servers cost tokens in every Claude Code turn; per-project servers
  only inside that project. Run `claude-context-audit.sh` after changing the
  global roster, and `claude-context-audit.sh --here` inside a project after
  enabling per-project servers there.
- Individual tools can be stripped from the payload with bare names in
  `permissions.deny` in `dotfiles/.claude/settings.json`:
  `mcp__<server>__<tool>`.

## Adding a server

1. Decide the scope. Global only if nearly every project uses it.
2. Add one line to `dotfiles/mcp-servers.conf` (global) or
   `dotfiles/mcp-projects.conf` (per-project): `name|stdio|command args` or
   `name|http|url`. Names are letters, digits, `-`, `_`; a leading `~/` is
   expanded. A catalogue name must not repeat a roster name (tested).
3. If it needs a binary, add the formula to `MCP_SERVERS_FORMULAS` in
   `apps/mcp-servers.sh`; if it needs a secret, write a launcher like
   `bin/github-mcp.sh` that fetches it at start rather than storing it.
4. Add the row here, update the `mcp-servers` rows in `README.md` and
   `docs/howto.md`, run `tests/run.sh`. Global changes land on the next
   `./update.sh`; catalogue changes need `mcp-project.sh add` per project.
