# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this repo is

`gvo-skills` is a centralized Claude Code skill library, kept as the single source of truth across three environments. The root is pure markdown + shell — no build, no tests, no CI, no linter. The sole exception is `mcp-server/`, a TypeScript Cloudflare Worker subproject with its own `package.json` and deploy pipeline (see [The mcp-server Worker](#the-mcp-server-worker) below).

| Environment | Clone | Skills symlink |
|---|---|---|
| WSL (CLI) | `~/gvo-skills` | `~/.claude/skills -> ~/gvo-skills/skills` |
| Windows (Desktop) | `C:\dev\gvo-skills` | `C:\Users\Lando\.claude\skills -> C:\dev\gvo-skills\skills` (junction) |
| VPS | `~/gvo-skills` | `~/.claude/skills -> ~/gvo-skills/skills` |

Edits land here → `git push` → other environments pull via `./sync.sh`. Claude Code Desktop's `SessionStart` hook calls `sync.sh` automatically; CLI and VPS run it manually. Pushes that touch `mcp-server/` additionally trigger a Cloudflare Workers Builds deploy.

## Layout (the parts that matter)

```
gvo-skills/
├── skills/
│   ├── nexus/                              # Orchestrator. Has its own CLAUDE.md — read it.
│   │   ├── SKILL.md                        # Auto-loaded master skill
│   │   ├── registry.json                   # Canonical skill index (single source of truth, 65 entries)
│   │   ├── pipeline/                       # 7 phase files
│   │   ├── agents/                         # 6 expert personas
│   │   ├── skills/                         # 28 nested Tier-1 skills (siblings live at top level)
│   │   └── references/                     # 16 Tier-2 reference docs
│   ├── awesome-claude-corporate-skills-main/   # Vendored bundle (166 skills, 14 role categories)
│   │                                       # Treat as READ-ONLY. Register via scripts/sync-bundle-registry.py.
│   ├── <67 top-level skills>/              # gvo-router, gvo-router-cc, from-prompter, kc-trivia-work, etc.
│   ├── learned/                            # Gitignored placeholder (skill-evolution output)
│   └── user/                               # Gitignored placeholder
├── mcp-server/                             # Cloudflare Worker exposing this repo to claude.ai cloud over MCP
│   ├── src/{index,mcp,tools,github}.ts     # Hono entrypoint + JSON-RPC dispatcher + tool impls + GitHub adapter
│   ├── README.md                           # Setup, deploy, troubleshooting — read it before touching this
│   ├── package.json                        # The ONLY npm project in this repo
│   └── wrangler.toml                       # GITHUB_OWNER/REPO/REF + KV namespace binding
├── scripts/
│   ├── sync-bundle-registry.py             # Bundle import tool (audit | stub | apply)
│   └── validate.py                         # Manual pre-commit validator (description cap, registry integrity)
├── setup.sh                                # One-time per-env install (creates symlink, registers chrome-devtools MCP)
└── sync.sh                                 # Daily pull + symlink verify + inventory
```

A root-level `registry.json` previously existed as a subset mirror of nexus's. It was removed because only `gvo-router` read it and a single source of truth is cleaner. `skills/nexus/registry.json` is now the only registry.

## SKILL.md anatomy

Frontmatter is just two fields (no `allowed-tools` in this repo — it's a harness concept, not a skill-file concept):

```yaml
---
name: <directory-name>
description: >
  Plain-English sentence describing what the skill does, followed by trigger
  phrases inline: 'Trigger on "phrase one", "phrase two", "phrase three"' or
  'Use when the user wants X, Y, or Z'. Activation is matched against this
  text — without trigger phrases the skill will never load.
---

# <Title>

<body>
```

The folded scalar (`description: >`) lets the description span multiple lines while collapsing to one paragraph at parse time. Use it for anything longer than ~80 chars.

### The 1024-character description limit (claude.ai cloud)

claude.ai cloud sessions enforce a **1024-character cap on each skill's description**. Skills with longer descriptions fail to register and cannot route work.

Two independent sources confirm the cap:

1. Commit `a2db4d7` in this repo — fixed `gvo-router` from 1035 chars (broken) to 891 chars (working).
2. `agentsys/checklists/new-skill.md:21` (mature plugin ecosystem under the `agent-sh` org) — documents "Max 1024 characters" as the canonical skill description limit.

Anthropic's public skill docs describe the progressive-disclosure use of the description field but don't publish the numeric cap. Treat 1024 as the hard upper bound; aim for ≤ 900 for safe headroom.

Before committing a new or edited SKILL.md, run `python3 scripts/validate.py` — it flags `DESC_OVER_LIMIT` (FAIL, > 1024) and `DESC_NEAR_LIMIT` (WARN, 900–1023). Or measure a single file directly:

```bash
python3 -c "
import re, yaml, sys
with open(sys.argv[1]) as f:
    fm = yaml.safe_load(re.match(r'^---\n(.*?)\n---', f.read(), re.DOTALL).group(1))
print(len(fm['description'].strip()))
" skills/<name>/SKILL.md
```

Claude Code (Desktop/CLI) is more permissive than the cloud, but the same skill files are used by both — keep all descriptions under 1024.

## The canonical registry

`skills/nexus/registry.json` is the **only** registry. 65 entries (current). Three skills read it: `nexus` and `gvo-router-cc` from the local filesystem (Claude Code Desktop / CLI / VPS), and `gvo-router` via the `gvo-skills-mcp` Worker (claude.ai cloud).

When adding a top-level skill:

1. Create `skills/<name>/SKILL.md` with valid frontmatter (`name`, `description`).
2. Run `python3 scripts/validate.py` to confirm the description is under 1024 chars and the frontmatter parses.
3. Add an entry to `skills/nexus/registry.json`. Use the schema below.
4. Commit and push. Run `./sync.sh` on other environments.

Entry schema:

```json
{
  "id": "<name>__imp_<8-hex-chars>",
  "name": "<name>",
  "description": "<≤280 chars; can be a trimmed version of SKILL.md description>",
  "path": "<see path rules below>",
  "category": "planning|delivery|review|workflow|...",
  "tags": [],
  "triggers": ["phrase one", "phrase two"],
  "isActive": true,
  "source": "<provenance label, e.g. 'gvo-skills' or upstream repo slug>"
}
```

Path resolution (relative to `skills/nexus/`):

| Skill location | Path field |
|---|---|
| Nested under nexus at `skills/nexus/skills/<name>/SKILL.md` | `skills/<name>/SKILL.md` |
| Top-level sibling at `skills/<name>/SKILL.md` | `../<name>/SKILL.md` |
| Vendored in the corporate-skills bundle | `../awesome-claude-corporate-skills-main/<category>/<name>/SKILL.md` |

`triggers: []` (empty) means the skill relies on description-text matching only — less reliable. Populate `triggers` explicitly for new entries.

## The vendored corporate-skills bundle

`skills/awesome-claude-corporate-skills-main/` is a flattened vendor of [hesreallyhim/awesome-claude-corporate-skills](https://github.com/hesreallyhim/awesome-claude-corporate-skills) — 166 SKILL.md files across 14 role categories (`00-meta` through `13-document-processing`). `INDEX.md` at the bundle root catalogs all 166.

**Do not edit files inside this directory by hand.** It's vendored — changes get clobbered on next vendor refresh.

To register additional bundle skills in nexus:

```bash
# 1. Audit: see what's net-new vs. what collides with existing nexus/PLUGIN_SKILLS entries
python3 scripts/sync-bundle-registry.py audit skills/awesome-claude-corporate-skills-main

# 2. Stub: emit skeleton entries with triggers=[] for human curation
python3 scripts/sync-bundle-registry.py stub skills/awesome-claude-corporate-skills-main --out candidates.json

# 3. Hand-edit candidates.json — at minimum fill in `triggers` for each entry

# 4. Apply: append validated entries to skills/nexus/registry.json (skips collisions)
python3 scripts/sync-bundle-registry.py apply candidates.json
```

The script writes to `skills/nexus/registry.json` (the only registry). `PLUGIN_SKILLS` inside the script is the list of skill names already provided by the Claude Code harness (`claude-api`, `nexus`, `from-prompter`, etc.) — these are skipped to prevent double-registration. Update `PLUGIN_SKILLS` when Anthropic ships new plugin skills.

Currently 21 of the 166 bundle skills are registered (commit `6b2d3ef`).

### Vendored bundle patches (applied 2026-05-18 — see PATCHES.md)

The bundle originally shipped with 37 frontmatter bugs (28 BAD_FRONTMATTER, 1 MISSING_DESCRIPTION, 8 NAME_DIR_MISMATCH). Rather than leave them as permanent validator noise, they've been patched locally and the manifest of changes is documented in [`skills/awesome-claude-corporate-skills-main/PATCHES.md`](skills/awesome-claude-corporate-skills-main/PATCHES.md). That file also contains a pre-filled issue body for upstream PR submission to [hesreallyhim/awesome-claude-corporate-skills](https://github.com/hesreallyhim/awesome-claude-corporate-skills).

**If the bundle is re-vendored from upstream**, the patches will be overwritten — re-run the equivalent fix logic from PATCHES.md, OR (preferred) submit the upstream PR so the fixes come back via the next refresh.

**Documented intentional mismatches (allowlisted in `scripts/validate.py`):**

- `skills/everything-claude-code/SKILL.md` — `name: everything-claude-code-conventions` (historical migration name). Allowlisted via the `HISTORICAL_NAME_DIR_MISMATCHES` set in validate.py.
- 4 disambiguator cases in `05-sales/` (`call-prep-common-room`, `prospect-common-room`, `account-research-common-room`, `prospect-apollo`) — the dir suffix distinguishes platform variants of the same logical skill. validate.py accepts `name + suffix == dir` via the `DIR_NAME_DISAMBIGUATORS` tuple.

After these patches and allowlists, `python3 scripts/validate.py` returns **0 FAIL** on a clean tree. Warnings (`DESC_NEAR_LIMIT`) remain but are advisory only — none over the 1024-char hard cap.

## The mcp-server Worker

`mcp-server/` is a Cloudflare Worker (TypeScript + Hono) that exposes the public GitHub state of this repo as an MCP server over HTTP. It exists because **claude.ai cloud sessions cannot read the local filesystem** — the `gvo-router` skill (cloud-side counterpart to `nexus`) needs to read `skills/nexus/registry.json` and individual SKILL.md files at runtime. The Worker proxies GitHub Raw + Tree API + a small in-Worker substring grep, cached in KV with a 5-minute TTL. It supersedes `from-desktop` **for this one job** — serving the skill library to `gvo-router`. `from-desktop` itself is a separate connector that is still active: it serves the LIVE local filesystem (uncommitted changes included) from Lando's own machine, not from a VPS, and was never retired. The two are not interchangeable — this Worker reads the repo's pushed state, `from-desktop` reads the working tree.

- **Deployed at**: `https://gvo-skills-mcp.lando555.workers.dev`
- **Endpoints**: `POST /mcp` (JSON-RPC 2.0; honors both `application/json` and `text/event-stream` Accept headers — claude.ai's client requires SSE in practice), `GET /health`, `GET /` (banner), `GET /mcp` with SSE (empty-stream stub for clients that probe it)
- **Tools** (all read-only, names match the `codebase_*` suffixes `gvo-router/SKILL.md` §1 scans for): `codebase_list_allowed_roots`, `codebase_read_file`, `codebase_list_directory`, `codebase_find_files`, `codebase_search_code`
- **Source of truth for reads**: GitHub `main` branch via `wrangler.toml`'s `[vars]` (`GITHUB_OWNER=o4villegas`, `GITHUB_REPO=gvo-skills`, `GITHUB_REF=main`). Local working-tree changes are invisible until pushed.
- **Trust boundary**: the public repo. No auth; anyone with the URL gets the same reads.
- **KV namespace**: `CACHE` binding (id in `wrangler.toml`), 300s TTL per path.

Detailed setup, the GitHub-API/KV cache key schema, and a troubleshooting table live in `mcp-server/README.md` — read that before deploying or debugging. A one-shot probe at `scripts/probe-mcp-sse.sh` exercises all four JSON/SSE response paths against production; run it after each deploy.

## Common commands

### Repo root (skill library)

```bash
./setup.sh                              # First-time per-env install (creates symlink, registers chrome-devtools MCP)
./sync.sh                               # Daily: git pull --ff-only + symlink verify + inventory
./sync.sh --force                       # Skip ff-only check (rarely needed)
python3 scripts/validate.py             # Pre-commit gate: description cap, frontmatter, registry integrity
python3 scripts/validate.py --quiet     # Summary line only
python3 scripts/validate.py --json      # Machine-readable findings
git push origin main                    # Triggers env propagation on next sync.sh + auto-deploys mcp-server/ if it changed
```

### mcp-server/ subproject (Cloudflare Worker)

```bash
cd mcp-server
npm install                             # one-time
npm run dev                             # wrangler dev → localhost:8787
npm run typecheck                       # tsc --noEmit (only build-style gate in the repo)
npm run deploy                          # wrangler deploy (skip unless out-of-band — git push to main auto-deploys)
npm run tail                            # stream production logs
```

There is no `npm test`, `make`, or `pytest` anywhere in this repo. `mcp-server/` has `npm run typecheck` but no test suite. Validation is otherwise manual:

- **Full validator**: `python3 scripts/validate.py` — runs in ~0.1s on the whole repo. Checks description length, frontmatter integrity, registry JSON well-formedness, and registry path resolution. Exit code 0 (clean), 1 (FAIL), or 2 (WARN-only). 42 of the FAIL rows it currently reports are pre-existing upstream defects in the vendored corporate-skills bundle (documented above as "Known-broken vendored files") — treat exit 1 as a regression signal only when new FAILs appear outside that directory.
- **Single-file description check**: see the `python3` snippet in the 1024-character section above.
- **Registry JSON well-formed**: `python3 -c "import json; json.load(open('skills/nexus/registry.json'))"` after every registry edit.
- **Skill file count vs. registry count**: `find skills -maxdepth 2 -name SKILL.md | wc -l` and `grep -c '^      "name":' skills/nexus/registry.json` (already printed by `sync.sh`).
- **Worker liveness after deploy**: `curl https://gvo-skills-mcp.lando555.workers.dev/health` — expects `{"status":"ok",...}`.

## Cross-environment gotchas

- **`setup.sh` refuses to run from a UNC path** (`//wsl$/...`, `\\wsl$\...`). It must run natively — WSL bash inside WSL, PowerShell on Windows (using `mklink /J`), bash on the VPS. Running Windows-bash against a WSL path creates broken symlinks.
- **Windows symlinks** are directory junctions, not POSIX symlinks. README documents `cmd /c mklink /J "C:\Users\Lando\.claude\skills" "C:\dev\gvo-skills\skills"`.
- **Line endings**: `.gitattributes` forces LF for `*.sh` / `*.bash` to prevent `bash\r` errors on WSL. Keep it that way.

## What NOT to do in this repo

| Don't | Do |
|---|---|
| Edit files inside `skills/awesome-claude-corporate-skills-main/` | Submit upstream or wrap in a new top-level skill |
| Add a skill without updating `skills/nexus/registry.json` | The registry IS the discovery surface — add an entry with triggers |
| Write skill descriptions over 1024 chars | Trim with ≥100 char headroom; use `description: >` for multi-line. Run `python3 scripts/validate.py` to confirm. |
| Skip `triggers` in new registry entries | Populate explicitly — empty triggers mean nexus won't match the skill |
| Run `setup.sh` from a UNC path | Run natively in each target environment |
| Commit `.claude/` | It's gitignored — per-checkout local config only |
| Resurrect the root `registry.json` | It was deleted on purpose; the nexus copy is canonical. Adding a second registry re-introduces drift. |
| Try to fix vendored corporate-bundle frontmatter errors | They're upstream — file an issue at hesreallyhim/awesome-claude-corporate-skills instead |
| Add build/test tooling unprompted to the repo root | The root is intentionally markdown+shell; `mcp-server/` is the one place TypeScript lives |
| `wrangler deploy` from `mcp-server/` while debugging locally | Push to `main` instead — Cloudflare Workers Builds runs the deploy, matching the canonical pipeline. Out-of-band `npm run deploy` masks builds-config bugs. |

## Nexus internals

Detailed runtime architecture (session enforcement, model lock, the seven-phase pipeline, anti-patterns) lives in `skills/nexus/CLAUDE.md`. Read that file before touching anything under `skills/nexus/` — it documents non-negotiable constraints (Opus 4.6 [1M] lock, `alwaysThinkingEnabled=true`, `MAX_THINKING_TOKENS=31999`, `/fast` blocked).
