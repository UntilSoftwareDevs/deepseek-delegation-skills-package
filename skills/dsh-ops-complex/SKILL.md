---
name: dsh-ops-complex
description: Coordinate complex operational tasks with DeepSeek ops-worker subagents — Kubernetes, Flux/GitOps, OpenBao, SSH/SCP, Docker, remote VMs, live QA, and noisy log triage. Load whenever a task touches live infrastructure, remote hosts, rollouts, or multi-step verification loops.
---

# DeepSeek Complex Ops & Live QA (`dsh-ops-complex`)

Empirical data (`n=296`) shows **live ops & E2E QA fail 29%–67% of the time when packed into one 300s subagent**, driven by 60s `bash` auto-backgrounding (`kubectl`/`flux`/`ssh` = 72% of all hangs) and retry spirals. **Fix the pattern, not the timeout.**

## 1. The Golden Rule: Parent State-Machine + Atomic `<60s` Probes

**NEVER** pack `edit -> git push -> wait for Flux -> inspect rollout -> restart pod -> run bot test` into one subagent. Run it as a fast **parent-controlled loop**:

```
1. Probe / Read-only snapshot  (ops-worker, <= 60s, single command batch)
2. Gemini decides exact fix    (safety gate for mutations / prod / secrets)
3. Apply single scoped change  (ops-worker, verify syntax/dry-run only)
4. ONE post-change check       (no polling loop! report current rev/phase)
```

- Reuse the **same warm `ops-worker`** across steps via `write agent://<id>` (7 min idle TTL) so it retains context without paying cold-start cost.
- Separate **`git push` + reconcile** from **post-rollout verification** and **live QA/bot runs**.

## 2. Mandatory Anti-Hang Guardrails (Include in Every Ops Prompt)

- **No polling loops:** forbid `for i in $(seq ...)`, `while`, or `sleep > 5`. Run **one** snapshot command and report current status.
- **Explicit short timeouts on every network/cluster command:**
  - `ssh -o BatchMode=yes -o ConnectTimeout=8 -o ServerAliveInterval=5 -o ServerAliveCountMax=2`
  - `kubectl --request-timeout=15s`
  - `flux ...` (avoid `--timeout=60s` unless strictly necessary; prefer single status read)
  - `curl -sS --max-time 10`
- **Windows/remote shell pitfalls:** prefer `python3 -m zipfile` or `tar` instead of assuming `unzip` exists; watch Windows vs POSIX paths (`C:\...` vs `/c/...`).
- **2-strike / `bg60` hard stop:** if a command backgrounds at 60s or fails twice the same way, **stop retrying** and reply immediately with `ESCALATE:`.
- **Scratch in `/tmp` only:** never leave probe scripts or extracted JARs in the repo worktree.

## 3. Prompt Template (`agent: "ops-worker"`)

```text
# Target
Context/Host: <exact kube context / ssh alias / namespace>
Non-goals: Do NOT modify Git files / unrelated namespaces / run polling loops. Put temp files in /tmp only.

# Actions (<= 4 atomic steps, prompt < 1,200 chars)
1. <single read-only or scoped command with explicit timeout>
2. <single verification command>

# Escalation & Output
If blocked, conflicting with AGENTS.md, command hits 60s background, or 2 identical failures occur: stop and reply `ESCALATE: <reason>`.
Reply in <= 12 lines: exact status/rev/exit codes/key log lines. Prefix unverified items `UNKNOWN:`.
```

## 4. Safety Officer Gate & Mid-Flight Rescue

- **Gemini owns:** privilege boundaries, OpenBao/OIDC/secret design, PV `Retain`/destructive ops, DNS A/AAAA/SRV checks, and final prod mutation approval.
- **Log triage:** never read raw noisy pod/daemon logs in Gemini; delegate with `<= 8 lines` output cap.
- **Mid-flight timers:**
  - **`t=90s`:** if `ops-worker` has `bash >= 5` and no decisive output/write yet, inspect progress or narrow scope via IRC.
  - **`t=235s`:** send hard `stop_order` before the 300s cap:
    `STOP IMMEDIATELY. Do NOT call any tools or run any commands. Reply right now from current context in <= 10 lines (prefix unverified items with UNKNOWN:).`
- **Repro static hypotheses:** if a subagent proposes a runtime flag fix from static inspection alone, run one minimal live check before rolling out.
