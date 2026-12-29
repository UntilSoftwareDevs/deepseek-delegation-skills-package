---
name: deepseek-delegation
description: Lightweight router for delegating work from Gemini to DeepSeek V4.1 Flash subagents in omp (agy-dsh preset). Use whenever offloading tasks, splitting work in parallel, or deciding whether to delegate vs solve directly; loads specialized dsh-* skills only for complex or domain-specific work.
---

# DeepSeek Delegation (`omp` / `agy-dsh`)

**Goal:** Let **DeepSeek do the heavy lifting** while saving Gemini's **attention, parent context window, and turn count**. DeepSeek tokens are effectively free and relaxed wall-clock is fine **as long as progress is productive** — the real cost is Gemini turns, duplicate reads, and unguided thrashing.

## 1. Core Bias: DeepSeek Executes, Gemini Guides

- **Default to parallel read-only scouting** (`code-scout`, `research-scout`, `scout`) before touching code or asking the user.
- **Let DeepSeek own execution:** prefer giving DeepSeek complete, well-scoped slices (or a persistent warm `ops-worker` guided via IRC checkpoints) rather than bouncing every trivial command back to Gemini.
- **Do NOT duplicate scout/worker reads in Gemini:** never re-read files or re-fetch external doc/API URLs a subagent already covered. If you need exact lines to edit or decide, ask the **warm subagent** via `write agent://<id>` for a verbatim `<= 20 line` excerpt.
- **Keep parallel read-only scouts warm alongside execution:** while an `ops-worker` advances stateful work, dispatch `code-scout` / `research-scout` proactively for uncertain flags, versions, or cross-file references rather than letting the worker guess.
- **Keep Gemini for judgment and prose:** global architecture, invariants, security/privilege tradeoffs, cross-slice synthesis, steering a drifting worker, final go/no-go, and **writing docs / maintenance records / summaries directly** (delegating prose spec ≈ writing it yourself and loses nuance; only delegate raw factual gathering/tables).
- **Synthesize for the user, never act as a DeepSeek relay:** at completion, never dump/forward raw subagent reports (or untranslated English dumps) straight back to the user. Reconcile all subagent outputs (conflicts, side effects, open gaps, verified vs `UNKNOWN:`) into one coherent, user-facing report in the user's language.

## 2. Two-Track Scheduling & Skill Routing

Match the collaboration mode — and **load an additional `dsh-*` skill if the task transitions into a new phase** (e.g., from `dsh-code-analysis` into `dsh-ops-complex` or `dsh-multi-slice`):

| Mode | Signals | What to do |
|---|---|---|
| **Simple** | Single clear lookup or scoped edit, `≤ 2` targets | **Dispatch directly** to `code-scout` / `research-scout` / `ops-worker` / `task`. Skip extra skill reads. |
| **Track A: Parallel Fan-out** | Independent modules, docs/plugins, or disjoint code edits (`4+` files) | Spawn 2–4 parallel siblings (`wake: "all"`). Bound by **target count**, not prompt chars. |
| **Track B: Warm Checkpoint Worker** | Stateful live ops, debugging, VM/E2E testing, rollout triage | Keep **one warm `ops-worker`** alive across phases; let it work autonomously inside each checkpoint and steer via `write agent://<id>` at decision points or drift. |
| **Entangled / Irreducible** | Tightly coupled invariants where splitting the spec ≈ solving it | **Solve directly in Gemini**. Optional: send a quick `code-scout` for raw lookup first. |

**Tradeoff: Split Wide (many) vs Keep Together (fewer/1 warm worker):**
- **Split to 2–4 parallel subagents** when subtasks are **orthogonal** (disjoint files/modules/plugins/hosts), writing the split spec is cheaper than running sequentially, and isolating a slow/hanging branch keeps the rest moving.
- **Keep in 1 warm worker (with mandatory IRC gate)** when steps share **mutable state or investigation context** (VM/SSH session, live pod triage, iterative debug loop), or when splitting would force Gemini to repeat context, synthesize fragmented logs, or take extra relay turns.
- **Avoid over-splitting:** if each slice bounces trivial commands back to Gemini, you trade DeepSeek time for higher Gemini turn/token cost.

**Specialized skills (load proactively on phase match, not only for ops):**
- `dsh-code-analysis` — **多模块/跨目录只读排查**、架构审计、调用链追踪（`> 2` 目录或 `> 3` 问题时必加载）
- `dsh-research` — 外部资料查找 / 官方文档 / 版本兼容性 / API 与源码查证
- `dsh-ops-complex` — 复杂运维（K8s / Flux / OpenBao / SSH / Docker / VM / Live QA）
- `dsh-multi-slice` — **4+ 文件并行开发/重构**、互斥文件所有权与对等 IRC 协作（必加载）

## 3. Subagent Roster (`omp` native `autoloadSkills` + `hide: true`)

Domain discipline is auto-injected into DeepSeek at **zero Gemini context cost** — never read or restate hidden skills in prompts:

| Agent | Model | Tools | Best for |
|---|---|---|---|
| `code-scout` | `@smol` | `read, grep, glob, ast_grep` (no `bash`) | Local code/repo audits with exact `path:line` |
| `research-scout` | `@smol` | `read, grep, glob, web_search` (no `bash`) | Docs, CVEs, releases, API & primary-source checks |
| `ops-worker` | `@task` | full (`bash`, `edit`, etc.) | K8s/SSH/ops, debugging, scoped edits (read-only first) |
| `task` / `sonic` | `@task` / `@smol` | full | General code slices / strictly mechanical edits |

## 4. Universal Guardrails (Empirical)

Apply on every non-trivial dispatch:
- **Bound workload, NOT prompt chars:** a short 800-char prompt covering 6 plugins or 8 directories still explodes tool calls. Enforce **object-count limits**:
  - `code-scout`: **`≤ 2` subdirectories/modules** and **`≤ 3` specific questions**.
  - `research-scout`: **`≤ 2` plugins/libraries/topics** per scout.
  - `task` (edit slice): **`≤ 2–3` owned files**.
  - `ops-worker`: one clear phase goal per dispatch (internal iteration allowed; checkpoint if stuck).
- **Anti-hang rules (shell/ops):** NO `for`/`while`/`sleep` polling loops; run one snapshot and report. Add timeouts: `ssh -o BatchMode=yes -o ConnectTimeout=8`, `kubectl --request-timeout=15s`, `curl --max-time 10`. A single 60s auto-backgrounded command increases overrun odds **35×**.
- **4-word status protocol (use consistently):** `FACT:` (directly observed output/exit code/`path:line`), `UNKNOWN:` (unverified/missing), `CHECKPOINT:` (non-fatal progress, confirmed side effect with exact impact, or unexpected plan/impact warning — send to `agent://Main`), `ESCALATE:` (hard block, conflict, `bg60`, or decision requiring Gemini — stop mutating).
- **Side findings (no nested `task` in `omp`):** subagents cannot call `task` in `omp/19.8.16`. When a worker spots an out-of-scope anomaly worth checking, it sends non-blocking `SIDE_FINDING:` + `SUGGEST_SCOUT:` to `agent://Main` and continues its own lane; Gemini spawns the read-only scout in parallel.
- **Checkpoint / 2-strike / `bg60`:** if a command backgrounds at 60s, fails twice the same way, or spins for `~15` bash calls without forward progress, stop retrying and return `ESCALATE:` / `CHECKPOINT:` with a `<= 10 line` snapshot.
- **Output contract:** cap replies (`<= 12 lines` for ops/checks; tables with `path:line` + short verbatim excerpts for scouts when edits follow). Unverified items must start with `UNKNOWN:` or `[INFERENCE]`. Temp files use `mktemp` (bash) or `$env:TEMP` / `tempfile.gettempdir()` (Windows native) — never hardcode `/tmp` for `.exe` tools, never leave scratch in repo root.
- **Parent owns the phase gate (don't ask DeepSeek to guess when to report):** soft instructions like "stream findings when confident" are ignored. For multi-phase ops tasks, put a **mandatory gate** between Phase 1 (fast batched snapshot) and Phase 2: *"BEFORE Phase 2, you MUST call `write` (`path="agent://Main"`) with `FACT:` / `UNKNOWN:`."*
- **Warm reuse, steer first, hard-stop last:** reuse warm workers via `write agent://<id>` (7 min TTL) instead of respawning cold. Time is relaxed when productive — **steer via IRC first** if a worker drifts, polls, or repeats itself. Send the hard stop only when genuinely stuck or nearing the timeout cap:
  `STOP IMMEDIATELY. Do NOT call any tools or run any commands. Reply right now from current context in <= 10 lines (prefix unverified items with UNKNOWN:).`
- **No silent config drift:** `omp` relies on `task.agentModelOverrides: {}` and `task.capEffortAtParent: false` in `agy-dsh`. After harness restart/rebuild, check delivered `<task-result>` blocks before respawning; kill duplicates via `proc://<id>/kill`.

## 5. Self-Update

Only add terse, abstract, empirically verified coordination rules; never project facts or session logs.
