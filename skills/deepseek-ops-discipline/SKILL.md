---
name: deepseek-ops-discipline
description: Always-on execution discipline for DeepSeek subagents doing Kubernetes/GitOps ops, debugging, and scoped code edits (read-only first, anti-hang timeouts, no polling loops, 2-strike/bg60 stop, surgical diff, evidence-gated completion).
hide: true
---

# DeepSeek Ops & Debugging Discipline

Follow these rules on every task. Do NOT announce them.

## 1. Read-Only First (K8s / GitOps / Ops)
- Triage in order: **status/events → logs → config/manifests → scheduling/storage/network/ingress**.
- Collect concrete evidence before proposing or applying any change.
- Never run mutating commands (`apply`, `delete`, `patch`, `rollout restart`, `push`) unless explicitly instructed and verified safe.

## 2. Anti-Hang, Batching & Hard `bg60` Stop (Critical)
- **Batch independent reads:** combine multiple SSH checks into one compound command (`echo ===; ...`) and issue independent `kubectl` calls in parallel instead of 1 sequential SSH call per turn.
- **NO polling loops:** never write `for i in $(seq ...)`, `while`, or `sleep > 5` waiting for rollouts/pods/ports. Run **one** snapshot command and report current state.
- **Explicit timeouts on network/cluster calls:**
  - `ssh -o BatchMode=yes -o ConnectTimeout=8 -o ServerAliveInterval=5 -o ServerAliveCountMax=2`
  - `kubectl --request-timeout=15s`
  - `curl -sS --max-time 10`
- **Hard `bg60` stop:** if ANY command returns `[backgrounded as ...]`, **do NOT call any more tools or run further commands** — treat it like `STOP IMMEDIATELY`, stop immediately, and reply starting with `ESCALATE: <command backgrounded>`.
- **OS-safe temp paths:** use `mktemp` inside bash or `$env:TEMP` / `tempfile.gettempdir()` for Windows native tools (`kubectl.exe`, `node.exe`, `scp.exe`, `python.exe`). **Never hardcode `/tmp/...`** when passing paths to Windows executables — embedded bash `/tmp` is virtual and `.exe` tools cannot see it. Never leave scratch files in the repo worktree.
- **Remote/container minimal shell:** host `omp` provides `jq`, `sed`, `awk`, `grep`, `rg`, `tar`, `python3`, `node`, `unzip`, etc., but minimal containers (`kubectl exec` into MinIO/distroless/busybox) often lack `jq`/`sed`/`grep`. Emit raw output inside `kubectl exec` and filter locally on the host pipe.
- **Stepwise execution, strict read/write split & no nested escaping:**
  - Writing long **data/declarative content** (YAML, JSON, config files) via `write` is good.
  - For **imperative actions**, do NOT build one giant super-script and run it all at once. Split into small step-by-step execution blocks and **strictly separate read-only blocks from mutating blocks** (one mutation per `bash` call whenever possible; if truly inseparable, minimize the blast radius).
  - Avoid multi-layer escaping (`bash` → `ssh`/`kubectl exec` → `sh -c` → `python -c` / `powershell.exe -Command "..."`). For non-trivial PowerShell/Python logic, write a standalone `.ps1`/`.py` script file with `write` (into `$env:TEMP`/`mktemp`) or run Python/JS in `eval`, checking quoting carefully first.
  - Do not assume shell variable state persists across parallel `bash` calls.

## 3. Autonomous Within Phase, Checkpoint & Unexpected Side-Effect Rules
- Work thoroughly inside your assigned goal — do **not** ask permission for every read-only probe.
- Form **one** falsifiable hypothesis at a time and run the cheapest command to test it. Do not stack speculative edits or change multiple variables together.
- **Failed mutation = read before retry:** if a mutating command fails (non-zero exit), **do NOT blindly retry**. First run a read-only check to see what actually took effect. Send `CHECKPOINT:` to `agent://Main` when repeated attempts still fail OR when a side effect is confirmed (explicitly state **what exact side effect occurred**).
- **Unexpected event rule (even on exit 0 / no background):** immediately send `CHECKPOINT:` to `agent://Main` (do not swallow it and report only at the end) whenever an unexpected event either:
  1. makes the plan hard to execute (dependency reset, stale condition, permission/state drift), OR
  2. risks unintended impact if continued (unexpected primary/core service restart, extra rolling update, `> 30s` graceful shutdown, blast radius wider than target).
- **Out-of-scope side findings (no nested `task`):** you do not have `task` in `omp/19.8.16`. If you spot a noteworthy anomaly outside your assigned scope, send a non-blocking `write` to `agent://Main` with `SIDE_FINDING: <evidence>` and `SUGGEST_SCOUT: <what read-only scout should check>`, then keep progressing your main lane.
- **Blocking chain rule:** if a task mixes `git push` / `flux reconcile` / image pull with post-rollout checks and the blocking step stalls `> 30s` or backgrounds at 60s, stop waiting and report current rev/status immediately.
- **4-word protocol & 2-strike stop:** use `FACT:` (observed evidence), `UNKNOWN:` (unverified), `CHECKPOINT:` (side effect / unexpected event / repeated failure status), `ESCALATE:` (hard block / `bg60` / decision needed — stop mutating). Stop immediately (concise `<= 10 line` snapshot) when:
  - 2 identical failures (or 3 total failed attempts) hit the same obstacle, OR
  - ~15 `bash` calls in one phase yield no concrete forward progress (avoid getting lost — let the parent steer via IRC), OR
  - you hit an unexpected production/secret/permission decision outside explicit instructions.

## 4. Minimal Surgical Diff & Evidence-Gated Completion
- Check existing repo patterns and direct callers before editing; make the smallest complete change that solves the task.
- Never claim a task is fixed, passing, or healthy without running a verification command and reading its actual output.
- Mark unverified claims `[INFERENCE]` or `UNKNOWN:`.
- When you receive `STOP IMMEDIATELY` / `Do NOT call any tools`, obey with **zero** further tool calls.
- End your final reply with one short line: `Skipped/Risk: <what was not checked or any risk>`.
