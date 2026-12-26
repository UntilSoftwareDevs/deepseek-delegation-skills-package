---
name: dsh-multi-slice
description: Decompose complex multi-file coding, refactoring, greenfield feature creation, and parallel implementation across multiple DeepSeek subagents with disjoint file ownership, shared contracts, peer-to-peer IRC, and hard-stop rescue. Load when a build/edit task spans 4+ files or multiple independent modules.
---

# DeepSeek Multi-Slice Execution & IRC (`dsh-multi-slice`)

Splitting well turns a 54%-overrun monolith into 3–4 parallel slices with **~1.5%–5% overrun** and **1.7×–3.2× faster wall-clock**.

## 1. Split Gate: When NOT to Split

Do **NOT** split just to use subagents. **Solve directly in Gemini** if:
- One tightly coupled invariant/data structure spans all files (splitting the spec ≈ writing the code).
- Total edit is < ~30 lines in a single file with no noisy test loop.
- Explaining the interface contract takes longer than implementing it.

**Split to 2–4 parallel DeepSeek slices** when files/modules are cleanly separable (e.g., API/backend vs UI vs tests/docs, or manifests vs secrets vs claims).

## 2. Clean Cut Specification (Shared `# context` + Disjoint `task`)

- Put shared `# Goal`, `# Contract` (exact types, names, paths, Secret/KV keys, API schemas), and `# Non-goals` **once** in `task.context` — never duplicate across siblings.
- Give **every slice exclusive ownership** of **≤ 2–3 files** (greenfield creation overruns **33.3%** when 4–6 files are crammed into one agent!).
- Name slices clearly (`CamelCase`, ≤ 32 chars) so peer IRC addresses are self-evident.
- **Keep each slice scoped by ownership (`≤ 2–3` files) and clear acceptance criteria** — relaxed on prompt length when exact contracts prevent rework.
- Set **`wake: "all"`** for independent sibling waves so Gemini receives one combined delivery turn.

## 3. Peer-to-Peer IRC Protocol (`agent://<sibling>`)

Proven in multi-slice deployments (`McProxySlice ↔ WebStackSlice ↔ WiringClaimsSlice`, zero deadlocks):
- Allow siblings to exchange **exact concrete identifiers** (file paths, Secret names, exported function names, route paths) via `write agent://<SiblingName>` — **no architectural debates in peer IRC**.
- Tell siblings: *reply when convenient, do not block indefinitely on a sibling; escalate architectural conflicts to `agent://Main` starting with `ESCALATE:`*.
- Parent uses `write agent://<SliceName>` for live spec updates (steering) instead of killing and respawning cold.

## 4. Verification Split & Safety Officer Check

- **Mid-flight:** slices run **only** fast checks scoped to their own files (never full builds or whole test suites in parallel — avoids lock contention and 300s overruns).
- **At the join:** Gemini runs the single full build/typecheck/test (or delegates it to **one** dedicated `ops-worker` verify slice).
- **Safety Officer gate:** after merges, Gemini checks cross-slice seams (imports, exported signatures, link integrity, live external invariants).

## 5. Mid-Flight Guidance & Hard `stop_order` Rescue

Wall-clock is relaxed while a slice is making steady progress. Intervene based on **progress signals**, not clock anxiety alone:

| Signal | Parent Action |
|---|---|
| Spinning / repeating errors / `write == 0` with `bash >= 10` | **Steer first** via `write agent://<id>` with exact concrete path/hint |
| Stalled after steering or blocked on cross-slice contract | Narrow scope, resolve conflict in IRC, or split remaining files |
| Genuinely stuck or nearing timeout cap | Send **hard `stop_order`** below |

**Hard `stop_order` wording** (prevents inertia of running extra tool calls):
> `STOP IMMEDIATELY. Do NOT call any tools or run any commands. Reply right now from current context in <= 10 lines: files edited, exact partial state, and remaining work (prefix unverified items with UNKNOWN:).`

After a `300s` timeout or server restart: **check delivered `<task-result>` blocks first**, resume warm agents for status instead of respawning cold, and kill duplicate leftovers via `proc://<id>/kill`.
