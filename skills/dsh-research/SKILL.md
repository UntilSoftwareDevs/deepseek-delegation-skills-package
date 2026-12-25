---
name: dsh-research
description: Delegate external information gathering, official documentation lookups, version/API compatibility checks, GitHub/release audits, and multi-source technical research to parallel DeepSeek research-scout subagents. Load when answering requires web searches or reading long external pages without bloating Gemini's context.
---

# DeepSeek External Research (`dsh-research`)

Raw search results, HTML docs, changelogs, and issue threads are noisy and expensive in Gemini's context. Push all retrieval, filtering, and cross-checking into parallel `research-scout` subagents.

## 1. Slicing Strategy

Split broad research into **2–4 independent angles** (`wake: "all"`):
- **Example (library/migration):** (A) official docs / breaking changes for version X, (B) GitHub issues/PRs for exact error/edge case, (C) local repo usage (`code-scout`) to compare against upstream.
- **Example (vendor/service comparison):** one `research-scout` per candidate, with an **identical comparison schema** in `# Context` so Gemini compares apples-to-apples cleanly.
- Prefer **`research-scout`** (`read, grep, glob, web_search`, no `bash`) — cannot trigger 60s shell hangs. Use `task` only if `gh` CLI / `curl` / cloning a repo into `/tmp` is explicitly required.

## 2. Prompt Template

```text
# Context
Question: <1-line decision this research supports>. Target version/stack: <exact version + OS/runtime>.

# Target (angle: <name>)
Answer ONLY (<= 3 items):
1. <specific fact/config/flag/API question>
2. <edge case, compatibility limit, or version gate>

# Evidence Rules
- Prefer primary sources (official docs, release notes, source repo, RFCs) over blogs.
- Attach exact source URL + version + date (if shown) to every factual claim.
- Do NOT guess missing details; mark unverified items `UNKNOWN:` and blog-only claims `[INFERENCE]`.

# Output Contract
Terse markdown table/bullets (<= 25 lines). Include verbatim config keys, env var names, or error strings.
```

## 3. Guardrails & Gemini Synthesis

- **Version pinning:** always state the exact version/date in `# Context` — DeepSeek otherwise mixes v1/v2 or old blog advice.
- **Cross-check before mutating:** if two sources disagree or a single forum post recommends a risky flag, spawn one quick verification probe (or check actual upstream source/code).
- **Zero raw dumps:** if a doc page is huge, ask `research-scout` to extract only the relevant section/table — never ask Gemini to re-read the whole URL.
- **Warm follow-up:** refine queries on the same topic via `write agent://<id>` while idle.
