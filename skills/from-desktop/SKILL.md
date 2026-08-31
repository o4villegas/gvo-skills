---
name: from-desktop
description: >
  Codebase access bridge to Lando's live development machine. Use whenever a
  claude.ai task needs to read, search, or reason over his actual repos —
  PurfPulse, DocuDamage, cycleCRM, gvo-skills, service-planner, scorecard-app,
  room-render and everything else under /home/lando555 — or run commands on that
  machine. Serves the LIVE filesystem, uncommitted changes included, which is what
  makes it different from the gvo-skills MCP Worker (that one only sees what has
  been pushed to GitHub). Trigger on "from-desktop", "read my actual code", "what's
  on my machine", "check my working tree", "look at my uncommitted changes", "run
  this on my desktop". IMPORTANT: the bridge runs on Lando's own laptop, so it is
  only reachable while that laptop is awake. If tool calls fail, it is almost always
  asleep rather than broken — say so instead of diagnosing a configuration fault.
---

# from-desktop

> **This file is a version-controlled mirror.** The skill that actually runs lives in
> Lando's claude.ai skill settings — claude.ai is the source of truth at runtime. This copy
> exists so the text can be reviewed, diffed and restored. It is deliberately **not** listed
> in `skills/nexus/registry.json`: the skill is only meaningful in a claude.ai cloud session,
> and registering it would let `nexus` route Claude Code work to a connector it reaches a
> different way. Edit both together, or the mirror drifts.

## What it does

Exposes a read/search/execute interface over the live filesystem of Lando's development
laptop to claude.ai cloud sessions, which otherwise have no filesystem access at all.

Tools are surfaced with a per-setup hash prefix. Match on the **suffix**, never the prefix:

| Suffix | Use for |
|---|---|
| `__codebase_list_allowed_roots` | discover which folders are reachable — **call this first** |
| `__codebase_list_directory` | browse a tree |
| `__codebase_read_file` | read one file (supports line ranges) |
| `__codebase_read_multiple_files` | read several at once |
| `__codebase_search_code` | grep across a tree |
| `__codebase_find_files` | locate files by name |
| `__cli_execute_command` / `__cli_run_script` | run a command on the machine |
| `__codebase_ask_claude_code` | hand a task to Claude Code running there |

## Reachable folders

Do **not** assume the whole machine is readable. The allow-list was deliberately narrowed on
2026-08-31 so that a leaked address cannot expose personal files. Reachable:

- `/home/lando555` — all the repos and working trees
- `/mnt/c/service-planner`
- `/mnt/c/Users/Lando/KC` and `/mnt/c/Users/Lando/KC-Tampa` — the KC business data

Everything else under the Windows user folder — Documents, Pictures, Downloads, Google Drive,
browser and registry files — is intentionally blocked and will return
`Access denied: "<path>" is outside allowed directories.` That message means the allow-list is
working as designed. It is **not** a fault; do not try to route around it. If a genuinely
needed work folder is blocked, say which one and stop.

Always call `__codebase_list_allowed_roots` first rather than guessing — the list is served
live and is the authoritative answer.

## When calls fail

The bridge runs on a laptop, not a server. It is up only while that laptop is awake, and it
has historically been unreachable a large fraction of the time — every outage overnight o
away from the desk.

So when a call fails, the diagnosis is almost always **"the laptop is asleep"**, not a broken
configuration. Tell Lando plainly:

> "I can't reach your machine right now — the from-desktop bridge only runs while your laptop
> is awake. If it's asleep or shut down, wake it and re-trigger. If it's already awake, run
> `verify-bridge.cmd` on it and the check will say which layer is failing."

Do **not** speculate about a VPS, a rented server, or a hosting outage. There is no remote
host — this connector serves that one laptop and nothing else.

## Related

- `gvo-router` — the claude.ai orchestrator; reads the skill library through the gvo-skills
  MCP Worker, which is a **different** connector serving the repo's pushed state.
- `nexus` — the Claude Code equivalent, which reads the local disk directly and does not use
  this bridge at all.
