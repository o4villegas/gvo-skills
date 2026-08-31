---
name: from-desktop
description: >-
  Codebase access bridge to Lando's live development machine. Use whenever a
  claude.ai task needs to read, search, or reason over his actual repos —
  PurfPulse, DocuDamage, cycleCRM, gvo-skills, service-planner, scorecard-app,
  room-render — and everything else under /home/lando555, or run commands on
  that machine. Serves the LIVE filesystem, uncommitted changes included,
  which is what makes it different from the gvo-skills MCP Worker (that one
  only sees what has been pushed to GitHub). Trigger on "from-desktop", "read
  my actual code", "what's on my machine", "check my working tree", "look at
  my uncommitted changes", "run this on my desktop".
---

<!--
  PUBLIC MIRROR of the skill installed in Lando's claude.ai settings, which is the
  runtime source of truth. This repo is public, so this copy differs from the live
  file in exactly two documented ways:

    1. The bridge hostname is replaced with <your-bridge-host> throughout. A private
       host's address does not belong in a public repo.
    2. The connector-recovery step in Troubleshooting is CORRECTED here. The live
       file as written on 2026-08-31 told the operator to point the connector at
       the bare /mcp path; that path was deliberately closed on 2026-08-06 and
       returns HTTP 404 (verified 2026-08-31, legacy_mcp_open: false). Following
       it would break a working connector. Apply this correction upstream.

  Nothing else should diverge. If it does, the live copy wins — re-sync from it.
-->

# From Desktop — Live Codebase Access Bridge

You have access to Lando's full development environment through the `from-desktop`
MCP connector: a `codebase-mcp-server` instance running inside WSL (Ubuntu) on his
Windows desktop, fronted by a Cloudflare tunnel at `<your-bridge-host>`.

**There is no VPS.** The bridge runs on the desktop itself, behind that tunnel — that
is exactly why it goes down when the lid closes or the machine sleeps. Older docs
describing this as "VPS-hosted with git-synced snapshots" were wrong and have been
corrected. Do not go looking for a remote host to ssh into; there isn't one.

---

## Availability model — three states, not two

Sleep is the trigger; a login gate is why an outage can run long after the machine
wakes back up. Both matter, so check for both:

1. **Sleep/power** — the machine has to be on. Confirmed via Task Scheduler + Event
   Viewer: `WSL Bridge KeepAlive` runs as `LogonType: Interactive` on a logon trigge
   plus an hourly repeat, `WakeToRun: False`. A recorded sleep event (Kernel-Powe
   Id 42) and the service's stop in the journal match to the same second — sleep is
   the confirmed trigger, not an inference.
2. **Login gate** — the recovery task above cannot run while nobody is signed in,
   and cannot wake the machine. If nobody has physically signed back in yet, the
   bridge stays down even after the laptop itself wakes. A second task,
   `WSL Bridge Startup` (`LogonType: S4U`, boot trigger, `WakeToRun: False`), was
   registered 2026-08-31 to close the pre-logon gap — its config is confirmed, but
   whether it actually closes the gap in practice is **still unverified**. Eithe
   way, `WakeToRun: False` on both means **nothing on the laptop can wake it
   remotely** — it comes back only when someone powers it on and (probably) signs
   in, and not before.

**Check liveness with `web_fetch` before diagnosing anything else:**

`https://<your-bridge-host>/health`

**Use the `mcp.` subdomain and read the JSON body — not the HTTP status code.**
The apex domain returns HTTP 200 with the marketing site's HTML via SPA fallback,
even when the laptop is completely off. A status-code-only check there is a silent
false positive. The real bridge returns `application/json`; the apex returns
`text/html`.

| `/health` returns `{"status":"ok"...}`? | `from-desktop` tool calls failing? | Meaning |
|---|---|---|
| yes | no | Everything is fine. |
| yes | **yes** | **Bridge is up — the fault is the connector registration, not the machine.** Go to Troubleshooting → connector check, don't chase a power/login issue. |
| no | yes | Machine is asleep, off, or sitting at the Windows sign-in screen (logged out). |

That middle row is the expensive one to miss — a session can burn real time hunting
a "broken connector" (or a nonexistent VPS) while the bridge is answering every call
fine, just not the specific one that failed.

If it's the third row, tell Lando plainly:
> "I can't reach your machine right now — power it on and sign in to Windows; the
> bridge should come back within a minute of logon (or on its next hourly check)."

---

## Tool Reference

The connector exposes 12 tools as MCP tools — **they do not appear in `tool_search`.**
Naming is not stable across surfaces: on claude.ai they appear with a `/from-desktop:`
prefix, in Claude Code as `mcp__<hash>__`. **Match on the suffix, never the prefix.**
All `path` arguments are **absolute Linux paths** (`/home/lando555/...`) — never `~`.

### Discovery

| Tool suffix | Params | Use when |
|------|--------|----------|
| `codebase_list_allowed_roots` | (none) | First call of any session — the live list of repos and roots |
| `codebase_get_project_structure` | `path` | Full tree view of one project |
| `codebase_list_directory` | `path`, `max_depth` | Explore a directory with depth control |

### Search

| Tool suffix | Params | Use when |
|------|--------|----------|
| `codebase_find_files` | `path`, `pattern`, `max_results` | Find files by name regex |
| `codebase_search_code` | `path`, `query`, `file_pattern`, `max_results` | Grep-like content search |

### Read

| Tool suffix | Params | Use when |
|------|--------|----------|
| `codebase_read_file` | `path`, `start_line?`, `end_line?` | Read one file (smart truncation ~200k chars) |
| `codebase_read_multiple_files` | `paths` (array) | Batch-read up to 10 files (~30k chars each) |
| `codebase_get_file_info` | `path` | Size / mtime / type without reading content |

### Execute (touches the real machine — be deliberate)

| Tool suffix | Params | Use when |
|------|--------|----------|
| `codebase_ask_claude_code` | `question`, `project_path`, `max_turns` | Delegate multi-file reasoning or synthesis to a real Claude Code CLI session on the machine (~2 min budget) |
| `codebase_check_claude_status` | (none) | Verify the Claude CLI is installed/responsive |
| `cli_execute_command` | `command`, `working_directory` | One shell command (default ~30 s timeout) |
| `cli_run_script` | `script`, `working_directory` | Multi-line shell script (same timeout class) |

**Execution is live.** Commands run as Lando's user on his real machine against
real repos and real databases. Read freely; execute conservatively — prefe
read-only commands (`git status`, `ls`, `npm test`) and never run destructive
ones (`rm -rf`, `git reset --hard`, force-pushes) without his explicit say-so
in the conversation.

---

## Standard Recon Sequence

    Step 1: codebase_list_allowed_roots
    → identify the target repo (live list; repos change)

    Step 2: codebase_get_project_structure (path: /home/lando555/<repo>)
    → layout, framework, key files

    Step 3: codebase_read_multiple_files
    → CLAUDE.md, README.md, package.json, wrangler.json/toml (whichever exist)
    → stack, conventions, known issues

    Step 4: codebase_search_code / codebase_find_files
    → targeted deep-dive for the actual question

### Efficient patterns

- **Batch reads over sequential reads** — one `codebase_read_multiple_files`
  beats 5-10 single reads.
- **Search before read** — find the right files, then read only those.
- **Narrow searches** with `file_pattern` (regex) and specific identifiers
  (`query: "D1Database|env.DB"`, not `query: "database"`).
- **Use line ranges on truncation** — the truncation notice includes the omitted
  line range; follow up with `start_line`/`end_line`.
- **Don't re-explore** — reuse earlier structure/roots results from this
  conversation.
- **`codebase_ask_claude_code`** is the most powerful and most expensive tool.
  Use it for multi-file reasoning, running builds/tests, or synthesis. Skip it
  when 1-3 targeted reads answer the question.

---

## Reachable roots and project aliases

Only four roots are served — this was deliberately narrowed so a leaked address
can't expose personal files:

- **`/home/lando555`** — all repos and working trees (~100 entries; most of the
  root is loose one-off shell scripts, not projects — use the alias table below
  rather than browsing blind)
- **`/mnt/c/service-planner`** — ServPulse 1.0 / COGS Pulse reference
- **`/mnt/c/Users/Lando/KC`** and **`/mnt/c/Users/Lando/KC-Tampa`** — KC business
  data (menus, staffing plans, Toast exports)

Everything else under the Windows user folder — Documents, Pictures, Downloads,
Google Drive, browser and registry files — is intentionally blocked and returns
`Access denied: "<path>" is outside allowed directories.` That's the allow-list
working as designed, not a fault; don't try to route around it.

Active project aliases under `/home/lando555/<name>` (Lando names projects, not
paths — use this table to resolve a spoken name to a path):

gvo-skills · codebase-mcp-server · cycleCRM · portfolio · damagesuite ·
root-router · southern-roots-model · gaskit · crm-demo · PurfPulse ·
DocuDamage · scorecard-app · kc-cogs · gaskit-design-system · VoxFiles ·
gsplat · rb-sampler · KC-Rev-Menu · gsplat-gate · skill-evolution ·
room-render · agentsys · app-web · DAP-review · smokescan · LeadFlare ·
gvo-website · caterpillar-ranch · ruth-ai

Repos and aliases change — `codebase_list_allowed_roots` is the source of truth;
treat this table as a shortcut, not gospel.

---

## Constraints

1. **Live filesystem.** Uncommitted and unpushed work IS visible. Git state is
   real — a repo can be mid-rebase or on a feature branch. Check `git status`
   via `cli_execute_command` before reasoning about branch state.
2. **Size limits.** 200k chars per read (head+tail smart truncation), ~30k pe
   file in batch reads, 5 MB max file size, binary files refused by extension.
3. **Roots are enforced.** Only the four roots above are readable — trust
   `codebase_list_allowed_roots` over this doc if they ever diverge.
4. **Absolute paths only.** Never `~` or `$HOME`; relative paths resolve
   somewhere useless.
5. **tool_search will not find these tools.** They are connector tools — call
   them by suffix (see Tool Reference).

---

## Troubleshooting

### Every tool call fails / zero tools

1. **Liveness first:** `web_fetch` the health URL and read the JSON body (see
   Availability model's three-state table — don't stop at HTTP status).
2. If `/health` says ok but tools still fail, **check the connector registration:**
   `search_mcp_registry(keywords: ["from-desktop", "codebase"])`
   - `connected: false` → the connector can't reach a server that is demonstrably
     up, so the saved URL is wrong. **Do NOT point it at the bare `/mcp` path** —
     that endpoint was deliberately closed on 2026-08-06 and returns **HTTP 404**
     (verified 2026-08-31; the server reports `legacy_mcp_open: false`). The live
     endpoint is an unguessable secret path, and that URL *is* the only credential
     the bridge has. If it must be re-entered, Lando should read `MCP_PATH` from
     `/home/lando555/.cloudflared/codebase-mcp.env` on the machine and paste it
     into claude.ai → Settings → Connectors himself. **Never ask for that value in
     conversation and never echo it** — anything holding it gets shell access.
   - `connected: true`, `enabledInChat: false` → prompt enablement with
     `suggest_connectors`; trust whatever uuid the registry returns.
   - `connected: true`, `enabledInChat: true`, `tools: []` → tools load at
     conversation init — start a **new conversation**.
3. **Enabled mid-conversation?** Tools may still be absent — new conversation.

### File not found

The bridge is live, so "not synced yet" is never the reason. The path is wrong,
the repo moved, or the file genuinely doesn't exist — re-check with
`codebase_find_files` or `codebase_list_directory`.

### Fallback when the bridge is down and Lando needs answers now

- Ask him to upload the relevant files to the conversation.
- `conversation_search` for past discussions of the same code.
- `web_fetch` the GitHub repo if public.
- Be transparent: "I can't reach your machine right now — here's what I can
  work with instead."

---

## Integration with other skills

From-desktop is the **data layer** for codebase-aware skills (`from-prompter`,
`kc-pulse`, `ux-diagnostic`, and friends):

1. **Check connectivity FIRST** — `codebase_list_allowed_roots` before starting
   the parent skill's workflow, so a dead bridge surfaces before an interview,
   not midway through one.
2. **Run the recon sequence** against the target repo.
3. **Carry the context forward** — don't ask Lando to re-explain what the code
   already told you.

| Skill | What to read via from-desktop |
|-------|-------------------------------|
| `from-prompter` | Structure, CLAUDE.md, package.json, then files matching the prompt intent |
| `kc-pulse` | `/home/lando555/PurfPulse` — schema files, routes, D1 bindings (service-planner is the 1.0 reference) |
| `ux-diagnostic` | UI component dirs, routes, stylesheets, layout components |
