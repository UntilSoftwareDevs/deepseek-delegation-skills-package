---
name: deepseek-delegation
description: Lightweight router for delegating work from Gemini to DeepSeek V4.1 Flash subagents in omp (agy-dsh preset). Use whenever offloading tasks, splitting work in parallel, or deciding whether to delegate vs solve directly; loads specialized dsh-* skills only for complex or domain-specific work.
---

# DeepSeek Delegation (`omp` / `agy-dsh`)

**Goal:** Save Gemini's **attention, parent context window, and total token cost**. DeepSeek tokens are effectively free — slightly longer wall-clock is fine as long as the time is productive and moves the task forward.

## 1. Core Bias: Split Wide, Scout Heavy, Edit Light

- **Default to parallel read-only scouting** (`code-scout`, `research-scout`, `scout`) before touching code or asking the user.
- **Default to splitting** independent work into 2–4 parallel DeepSeek slices (`wake: "all"` batches siblings into one delivery turn).
- **Keep Gemini for judgment:** global architecture, invariants, security/privilege tradeoffs, cross-slice synthesis, and final go/no-go.

## 2. Complexity Gate & Skill Routing

Match the task tier — **do NOT load extra skills for simple work**:

| Tier | Signals | What to do |
|---|---|---|
| **Simple** | Clear single slice, `< 1,000 chars` prompt, ≤ 4 actions, no live-QA/polling | **Dispatch directly** to `code-scout` / `research-scout` / `ops-worker` / `task`. Skip extra skill reads. |
| **Complex / Specialized** | Multi-file refactor, cross-repo audit, deep external research, or live K8s/SSH/VM/QA ops | **Read the ONE matching skill below** (human or Gemini may pick it), then split & delegate. |
| **Entangled / Irreducible** | Deeply coupled invariants where splitting the problem ≈ solving it | **Solve directly in Gemini** — do not force artificial subagents. Optional: send a quick `code-scout` for raw lookup first. |

**Specialized skills (load on demand only):**
- `dsh-code-analysis` — 软件分析 / 跨模块调研 / 架构审计 / 大规模只读排查
- `dsh-research` — 外部资料查找 / 官方文档 / 版本兼容性 / API 与源码查证
- `dsh-ops-complex` — 复杂运维（K8s / Flux / OpenBao / SSH / Docker / VM / Live QA）
- `dsh-multi-slice` — 复杂多文件开发 / 重构 / 互斥文件所有权与对等 IRC 协作

## 3. Subagent Roster (`omp` native `autoloadSkills` + `hide: true`)

Domain discipline is auto-injected into DeepSeek at **zero Gemini context cost** — never read or restate hidden skills in prompts:

| Agent | Model | Tools | Best for |
|---|---|---|---|
| `code-scout` | `@smol` | `read, grep, glob, ast_grep` (no `bash`) | Local code/repo audits with exact `path:line` |
| `research-scout` | `@smol` | `read, grep, glob, web_search` (no `bash`) | Docs, CVEs, releases, API & primary-source checks |
| `ops-worker` | `@task` | full (`bash`, `edit`, etc.) | K8s/SSH/ops, debugging, scoped edits (read-only first) |
| `task` / `sonic` | `@task` / `@smol` | full | General code slices / strictly mechanical edits |

## 4. Universal Guardrails (Empirical — `n=296` sessions)

Apply on every non-trivial dispatch:
- **Keep slices small:** target **`prompt_chars < 1,200`**, **`≤ 5` action items**, **`≤ 2–3` files or questions** per subagent. Crossing `1,500 chars` / `7+` items spikes overrun rate 5×–15×.
- **Anti-hang rules (shell/ops):** NO `for`/`while`/`sleep` polling loops; run one snapshot and report. Add timeouts: `ssh -o BatchMode=yes -o ConnectTimeout=8`, `kubectl --request-timeout=15s`, `curl --max-time 10`. A single 60s auto-backgrounded command increases overrun odds **35×**.
- **2-strike / `bg60` stop:** if a command backgrounds at 60s or fails twice the same way, stop retrying and return `ESCALATE: <reason>`.
- **Output contract:** cap replies (`<= 8–12 lines` for ops/checks, tables with `path:line` for scouts). Unverified items must start with `UNKNOWN:` or `[INFERENCE]`. Temporary scripts go in `/tmp`, never repo root.
- **Warm reuse & early stop:** follow up via `write agent://<id>` while idle (7 min TTL) instead of respawning cold. If a non-scout task hits `t=235s`, send a **hard** stop before the 300s cap:
  `STOP IMMEDIATELY. Do NOT call any tools or run any commands. Reply right now from current context in <= 10 lines (prefix unverified items with UNKNOWN:).`
- **No silent config drift:** `omp` relies on `task.agentModelOverrides: {}` and `task.capEffortAtParent: false` in `agy-dsh`. After harness restart/rebuild, check delivered `<task-result>` blocks before respawning; kill duplicates via `proc://<id>/kill`.

## 5. Self-Update

Only add terse, abstract, empirically verified coordination rules; never project facts or session logs.
