---
name: dsh-code-analysis
description: Delegate complex software analysis, architecture audits, cross-module tracing, and large codebase investigations to parallel DeepSeek code-scout subagents. Load when a codebase question spans multiple modules, repos, or layers and would pollute Gemini's context window.
---

# DeepSeek Code Analysis & Audit (`dsh-code-analysis`)

Keep raw code dumps, grep hits, and AST scans inside DeepSeek; bring only verified `path:line` evidence and structural maps back to Gemini.

## 1. Decide: Split vs Direct

- **Split to 2–4 parallel `code-scout`s** when investigating multiple modules, entrypoints, call paths, configs, or competing hypotheses (e.g., frontend + backend + schema + tests).
- **Use a single `code-scout`** only when the question fits in **`≤ 2` subdirectories/modules** and **`≤ 3` specific questions**.
- **Solve directly in Gemini** when reading 1 known small file or tracing a single deeply entangled algorithm where summarizing loses the invariant.

## 2. Slicing Strategy (Zero-Overlap, Broad-to-Narrow)

Slice by **orthogonal axis** so siblings never re-read the same files:
- **By layer:** (A) routing/API entrypoint, (B) core domain/state machine, (C) persistence/external IO, (D) tests/config.
- **Bound target count (NOT just prompt chars):** max **`≤ 2` subdirectories/modules** and **`≤ 3` specific questions** per `code-scout`. A short prompt targeting 6–8 subdirectories still triggers 100+ tool calls and overruns.
- **Batch with `wake: "all"`** when Gemini needs the full picture to synthesize.
- Use `code-scout` (`read, grep, glob, ast_grep`, no `bash`) so searches cannot hang on a 60s shell timeout. Only use `ops-worker` / `task` if `git log`/`git blame`/CLI inspection is explicitly required.

## 3. Prompt Template

```text
# Context
Repo: <path or name>. Goal: <1-line question we are answering>.

# Target (slice: <name>)
Scope: <exact directories/modules>
Non-goals: Do NOT read lockfiles, dist/, node_modules/, target/, or docs/ unless listed. Do NOT run commands or edit files.

# Questions (<= 3)
1. <specific symbol/flow/config question>
2. <specific caller/callee/error-path question>

# Output Contract
Return concise markdown (tables/bullets):
- Exact `path:line` anchors for every claim.
- Key signatures/types/state transitions **plus short verbatim YAML/code excerpts (`<= 15 lines` per spot) when edits will follow** — so the parent does not need to re-read full files.
- Prefix anything not directly observed in code with `UNKNOWN:` (e.g. external deps, runtime env).
```

## 4. Synthesis & Verification Loop (Gemini)

1. Collect all slices; look for **contradictions or missing handoff seams** between slice A and slice B.
2. **Avoid re-reading audited files in Gemini:** if you need an exact surrounding block before editing, ask the warm `code-scout` via `write agent://<id>` for the verbatim snippet.
3. **Never trust static guesses about runtime flags or external libraries** — mark them `[INFERENCE]` or dispatch one follow-up `research-scout` / short live probe.
4. Keep speculative read-only `code-scout`s running while waiting on user clarification only if zero mutation risk.
