---
name: dsh-ops-complex
description: Coordinate complex operational tasks with DeepSeek ops-worker subagents — Kubernetes, Flux/GitOps, OpenBao, SSH/SCP, Docker, remote VMs, live QA, and noisy log triage. Load whenever a task touches live infrastructure, remote hosts, rollouts, or multi-step verification loops.
---

# DeepSeek Complex Ops & Live QA (`dsh-ops-complex`)

Live ops & E2E QA fail primarily from **60s `bash` auto-backgrounding (`kubectl`/`flux`/`ssh`) and unguided retry spirals** — NOT from DeepSeek spending productive time. Let DeepSeek do the legwork, controlled through **checkpoints and warm IRC steering** instead of bouncing every trivial command back to Gemini.

## 1. Choose Mode: Atomic Check vs Warm Checkpoint Worker

| Mode | When to use | Pattern |
|---|---|---|
| **Mode A: Quick Atomic Check** | Single read-only snapshot, status check, or noisy log slice | One short `ops-worker` call; returns `<= 10 lines`. |
| **Mode B: Warm Worker with Checkpoints** *(default for complex ops / VM / E2E / rollout)* | Multi-step debugging, VM test harness, Flux cutover + live verification | Keep **one warm `ops-worker`** alive across phases. Let it iterate freely inside the current phase; pause and return `CHECKPOINT:` / `ESCALATE:` at **decision gates or drift** so Gemini steers via `write agent://<id>`. |

**Phase boundaries for Mode B** (do NOT pack blocking waits and mutations blindly into one uncheckpointed run):
```
Phase 1: Triage & isolate cause   (ops-worker works autonomously; returns <= 12-line evidence snapshot)
  -> Gemini decides exact fix / safety gate (prod mutations, secrets, RBAC, PVs)
Phase 2: Apply & syntax-check     (same warm ops-worker via write agent://<id>)
Phase 3: Push/reconcile OR VM run (pause immediately if a single step blocks > 30s or bg60s)
Phase 4: Verify live outcome      (same warm ops-worker; exact status/rev/log proof)
```
- **Do NOT bounce trivial read-only probes back to Gemini** — let the warm worker gather what it needs inside a phase.
- **Do NOT re-run `kubectl`/`ssh` in Gemini** when the warm worker can execute the follow-up.

## 2. Mandatory Anti-Hang Guardrails (Include in Every Ops Prompt)

- **No polling loops:** forbid `for i in $(seq ...)`, `while`, or `sleep > 5`. Run **one** snapshot command and report current status.
- **Explicit short timeouts on every network/cluster command:**
  - `ssh -o BatchMode=yes -o ConnectTimeout=8 -o ServerAliveInterval=5 -o ServerAliveCountMax=2`
  - `kubectl --request-timeout=15s`
  - `flux ...` (avoid `--timeout=60s` unless strictly necessary; prefer single status read)
  - `curl -sS --max-time 10`
- **Windows/remote shell & temp paths:** host `omp` has all standard tools (`jq`/`sed`/`awk`/`grep`/`rg`/`tar` builtins, `python3`, `node`, `unzip`), but **minimal containers (`kubectl exec`) often lack `jq`/`sed`/`grep`** — emit raw output inside the container and filter locally on the host. Use `mktemp` (bash) or `$env:TEMP` / `tempfile.gettempdir()` (Windows native tools); **never pass `/tmp/...` to Windows `.exe` binaries**.
- **Stepwise & read/write split:** separate read-only snapshots from mutating commands (avoid super-scripts that mix `delete`/`apply`/`create` with reads or temp-file parsing). Write long YAML/JSON/scripts via `write` (or run Python/JS in `eval`) to avoid nested `ssh`/`sh -c`/`powershell -Command` escaping bugs.
- **Failed mutation & unexpected event reporting:** on failed mutation, **read live state before retrying** and send `CHECKPOINT:` with exact confirmed side effects. Even on exit 0, immediately send `CHECKPOINT:` for unexpected primary/core restarts, extra rollouts, `> 30s` graceful shutdowns, or plan-breaking state drift.
- **2-strike / `bg60` hard stop:** if a command backgrounds at 60s or fails twice the same way, **stop retrying** and reply immediately with `ESCALATE:`.
- **Scratch outside repo:** never leave probe scripts or extracted JARs in the repo worktree.

## 3. Prompt Template (`agent: "ops-worker"`)

```text
# Target
Context/Host: <exact kube context / ssh alias / namespace>
Non-goals: Do NOT modify Git files / unrelated namespaces / run polling loops. Use mktemp/$env:TEMP for temp files (never /tmp for Windows .exe). Keep read-only and mutating calls separate.

# Phase 1 (FAST snapshot — batch independent reads into 1–2 compound SSH/kubectl calls)
1. <compound read-only command with explicit timeout>

# MANDATORY GATE (do NOT skip)
Before starting Phase 2, call `write` (`path="agent://Main"`) with:
- `FACT: <directly observed output/path/line/exit code>`
- `UNKNOWN: <unverified item/hypothesis>`

# Phase 2 (after sending the IRC checkpoint; one small action block per call, read/write separated)
2. <deeper check / scoped fix / verification with explicit timeout>

# Hard Stops, Unexpected Events & Output
- On failed mutation: read live state first before retrying; send `CHECKPOINT:` if repeated failures or any confirmed side effect (state exactly what changed/deleted).
- On unexpected event (even exit 0: primary/core restart, extra rollout, >30s graceful shutdown, dependency drift): immediately send `CHECKPOINT:` to `agent://Main`.
- On out-of-scope anomaly: send non-blocking `SIDE_FINDING:` + `SUGGEST_SCOUT:` to `agent://Main` and continue your main lane.
- If blocked, conflicting with AGENTS.md, command hits 60s background (`[backgrounded as ...]`), 2 identical failures occur, a blocking push/reconcile/pull stalls > 30s, or ~15 bash calls yield no new progress: stop immediately (zero further bash) and reply `ESCALATE: <reason>`.
Final reply in <= 12 lines separating `FACT:` / `UNKNOWN:`.
```

## 4. Safety Officer Gate & Mid-Flight Guidance

- **Gemini owns:** privilege boundaries, OpenBao/OIDC/secret design, PV `Retain`/destructive ops, DNS A/AAAA/SRV checks, and final prod mutation approval.
- **Log triage:** never read raw noisy pod/daemon logs in Gemini; delegate with `<= 8 lines` output cap.
- **Steer first, hard-stop last (relaxed wall-clock):**
  - If the worker is **making steady progress** on a legitimate multi-step task, **let it finish**.
  - If it **loses direction** (polling, repeating the same error, probing unrelated pods/files), send a **steering IRC message** via `write agent://<id>` naming the exact next 1–2 commands or hypothesis shift.
  - Send the hard stop **only** if it is genuinely stuck, ignoring steering, or nearing the timeout cap:
    `STOP IMMEDIATELY. Do NOT call any tools or run any commands. Reply right now from current context in <= 10 lines (prefix unverified items with UNKNOWN:).`
- **Repro static hypotheses:** if a subagent proposes a runtime flag fix from static inspection alone, run one minimal live check before rolling out.
