# deepseek-delegation-skills-package

面向 **`omp` harness（`agy-dsh` 预设）** 的 **Gemini ↔ DeepSeek V4.1 Flash 分层协作 Skill 能力包**。

目标：在几乎不占用 Gemini 主上下文的前提下，通过 **轻量路由 + 按需领域 Skill + 子代理隐藏纪律（`hide: true` + `autoloadSkills`）**，最大化节省 Gemini 的注意力、上下文空间与总 token 成本（DeepSeek 成本极低，允许以少量有效墙钟换取更高质量与更低主模型消耗）。

---

## 目录结构

```text
deepseek-delegation-skills-package/
├── README.md
├── config.example.yml                 # omp config.yml 最小推荐片段
├── install.ps1                        # Windows PowerShell 一键安装（支持 -DryRun / -NoBackup）
├── install.sh                         # Linux / macOS / Git Bash 一键安装（支持 --dry-run / --no-backup）
├── skills/
│   ├── deepseek-delegation/           # [常驻轻量路由] 复杂性分流、通用护栏与 Skill 索引
│   ├── dsh-code-analysis/             # [按需加载] 软件分析 / 跨模块调研 / 架构审计
│   ├── dsh-research/                  # [按需加载] 外部资料查找 / 官方文档 / 版本兼容性
│   ├── dsh-ops-complex/               # [按需加载] K8s / Flux / SSH / Docker / VM / Live QA
│   ├── dsh-multi-slice/               # [按需加载] 多文件开发 / 重构 / 互斥切分与对等 IRC
│   ├── deepseek-ops-discipline/       # [hide: true] ops-worker 自动注入执行纪律（0 Gemini 成本）
│   ├── deepseek-code-scout-discipline/# [hide: true] code-scout 自动注入取证纪律（0 Gemini 成本）
│   └── deepseek-research-discipline/  # [hide: true] research-scout 自动注入溯源纪律（0 Gemini 成本）
└── agents/
    ├── code-scout.md                  # @smol · 只读本地侦查（无 bash，skills: []）
    ├── research-scout.md              # @smol · 只读外网查证（无 bash，skills: []）
    └── ops-worker.md                  # @task · 运维/调试/小改执行器（自动注入 ops 纪律）
```

---

## 三层协作架构

| 层级 | 组件 | Gemini 上下文成本 | 用途 |
|---|---|---|---|
| **1. 核心路由** | `deepseek-delegation` | 极小（仅 ~65 行） | 简单任务直接派发，不加载重型 skill；复杂任务按需加载 1 个 `dsh-*`；强耦合不可拆任务由 Gemini 直接解决 |
| **2. 专业领域 Skills** | `dsh-code-analysis` / `dsh-research` / `dsh-ops-complex` / `dsh-multi-slice` | 按需加载（平时仅元数据） | 人类可显式指定，Gemini 也可在任务变复杂/专业化时主动加载 |
| **3. 子代理隐藏纪律 + 定制角色** | 3 个 `hide: true` Skill + 3 个 `agents/*.md` | **0（完全不对 Gemini 暴露）** | 利用 `omp` 原生 `autoloadSkills` + `skills: []` + `tools` 白名单，把防挂起、引用规范、2-strike 熔断等纪律只注入 DeepSeek |

### 定制子代理一览

| Agent | 角色模型 | 工具集 | `skills` 过滤 | 自动注入纪律 |
|---|---|---|---|---|
| `code-scout` | `@smol` (`thinking-level: high`, `read-summarize: false`) | `read, grep, glob, ast_grep` | `[]`（剥离无关父 skill） | `deepseek-code-scout-discipline` |
| `research-scout` | `@smol` (`thinking-level: high`) | `read, grep, glob, web_search` | `[]`（剥离无关父 skill） | `deepseek-research-discipline` |
| `ops-worker` | `@task` (`thinking-level: high`) | 默认全量 | 保留项目技能可见 | `deepseek-ops-discipline` |

> `code-scout` 与 `research-scout` 刻意不授予 `bash`，从结构上杜绝 60s shell 自动后台化挂起。

---

## 快速安装

### Windows (PowerShell)

```powershell
# 先预览将写入的文件（不修改任何内容）
./install.ps1 -DryRun

# 正式安装到 ~/.agents/skills/ 和 ~/.omp/agent/agents/
./install.ps1
```

可选参数：`-SkillsDir <path>`、`-AgentsDir <path>`、`-NoBackup`（覆盖已有同名目录/文件时默认自动备份为 `.bak.<timestamp>`，传 `-NoBackup` 可跳过备份）。

### Linux / macOS / Git Bash

```bash
./install.sh --dry-run
./install.sh
```

可选参数：`--skills-dir <path>`、`--agents-dir <path>`、`--no-backup`。

### 合并 `omp` 配置

将 `config.example.yml` 中的关键片段合并到 `~/.omp/agent/config.yml`（按需调整你自己的 provider/model 名称）：

- **`task.agentModelOverrides: {}`**：确保 `modelPreset: agy-dsh` 生效，不被全局 override 覆盖。
- **`task.capEffortAtParent: false`**：允许 Gemini 跑 `low`/`medium` 时 DeepSeek 子代理仍保持 `high`。
- **`task.maxRuntimeMs: 300000`** + **`task.agentSoftRequestBudget`**：防止单子代理失控空转。

---

## 安装后验证

```bash
# 1. 确认 5 个可见 skill (hide: false) 与 3 个隐藏 skill (hide: true) 均已注册
omp skill list --json

# 2. 在新会话（或热加载支持下）派发两个极简冒烟任务
#    - agent: "ops-worker"   → 读取任意 JSON，确认回复末尾包含 Skipped/Risk:
#    - agent: "code-scout"   → 查询某个 key，确认包含精确 path:line 与 UNKNOWN:
```

---

## 使用方式

- **简单任务**：直接提出需求即可；`deepseek-delegation` 会指导 Gemini 直接派发 `code-scout` / `research-scout` / `ops-worker` / `task`，不加载额外的领域 skill。
- **复杂/专业任务**：
  - 人类可直接点名（例如“用 `dsh-ops-complex` 排查……” / “按 `dsh-code-analysis` 并行审计……”）；
  - Gemini 也可在识别出多文件重构、跨模块分析、外部调研或线上运维复杂性时主动加载对应 `dsh-*` skill。
- **不可拆分的强耦合任务**：直接由 Gemini 解决，避免为了用子代理而制造额外契约成本。

---

## 实证设计依据（`n=296` 历史协作统计）

本能力包的阈值与护栏来自对 **296 个独立 `gemini-helium → deepseek-v4.1-flash` 任务**（40 sessions、9 项目、6,161 次工具调用）的实测分析：

- **父上下文压缩比**：工具输出 **26.8:1**（节省 96.3%）、含思维链 **34.3:1**（节省 97.1%）；83 个多代理波次聚合加速 **1.69×**（中位 **1.73×**）。
- **风险主要来自 shell/运维阻塞而非纯文件探索**：
  - `bash` 触发 60s 自动后台化（`bg60 ≥ 1`）时超限率 **60.7% vs 4.2%**（OR=**35.26**），其中 `kubectl/flux/helm` + `ssh/scp` 占 **72.1%**；
  - 纯只读 `scout` 超限率仅 **1.0%**；`live_qa_or_e2e` 整包派发高达 **66.7%**。
- **单任务体积阈值**：`prompt_chars < 1,000` 超限率 **1.7%**，`≥ 1,500` 骤升至 **38.3%**；动作项 `≥ 7` 超限率 **29.1% vs 5.1%**（OR=**7.62**）。
- **早停窗口与硬话术**：`< 295s` 主动 `stop_order` 避开 300s 超时率 **90.9%**（事后补发仅 **6.2%**）；仅 **23.1%** 在软叫停后零额外工具调用即回，因此必须使用 `STOP IMMEDIATELY. Do NOT call any tools...` 硬指令。

---

## 卸载

删除已安装的同名目录与文件即可（不影响其他 skill 或 agent）：

```bash
# Skills
rm -rf ~/.agents/skills/{deepseek-delegation,dsh-code-analysis,dsh-research,dsh-ops-complex,dsh-multi-slice,deepseek-ops-discipline,deepseek-code-scout-discipline,deepseek-research-discipline}
# Agents
rm -f ~/.omp/agent/agents/{code-scout,research-scout,ops-worker}.md
```

---

## 维护原则

- 只向 `SKILL.md` 添加**抽象、可复用、经实证验证**的协作规则，避免写入项目私有路径或一次性会话日志。
- 若后续需要**运行时硬拦截**（例如自动提醒 `prompt_chars > 1,500` 或拦截 `for/sleep` 轮询命令），可在不改动本 Skill 包的前提下额外挂一个轻量 `omp` extension。
