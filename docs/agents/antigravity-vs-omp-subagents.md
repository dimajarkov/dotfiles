# Antigravity (`agy`) vs Oh My Pi (`omp`) Subagent Configuration

This document compares how Antigravity CLI (`agy` 1.5.25) and Oh My Pi (`omp` 19.3.0) are configured in this dotfiles repository and on this machine, with a focus on subagent discovery, schema, model routing, and runtime behavior.

## 1. Current Configuration Topology (Dotfiles & Machine State)

`omp` is managed end-to-end by Nix and Home Manager (`home.nix`), including its binary, config symlink, and per-subagent model overrides.
`agy` currently uses a standalone self-updating binary and only links its statusline script plus shared `AGENTS.md` and `.agents/skills` from `dotfiles`.
Neither global (`~/.gemini/config/agents/`) nor repository-scoped (`.agents/agents/`) custom subagents are defined for `agy` yet.

```mermaid
flowchart LR
  subgraph Repo["dotfiles repo (tracked in Git)"]
    HN["home.nix (Home Manager)"]
    AGMD["home/AGENTS.md"]
    SKILLS["home/.agents/skills/"]
    OMP_CFG["home/.omp/agent/config.yml"]
    OMP_NIX["nix/packages/oh-my-pi.nix"]
    AGY_SL["home/.gemini/antigravity-cli/statusline.sh"]
  end

  subgraph Shared["Shared Machine Paths"]
    U_AGMD["~/AGENTS.md & ~/.agents/AGENTS.md"]
    U_SKILLS["~/.agents/skills/"]
  end

  subgraph OMP["Oh My Pi (omp 19.3.0)"]
    OMP_BIN["~/.local/bin/omp (Nix binary)"]
    OMP_LIVE_CFG["~/.omp/agent/config.yml (writable symlink)"]
    OMP_LIVE_AG["~/.omp/agent/AGENTS.md"]
    OMP_AGENTS["~/.omp/agent/agents/ (untracked local)"]
    OMP_CUSTOM["browser_debugger.md & verifier.md"]
    OMP_OVERRIDES["task.agentModelOverrides (7 roles -> gpt-6.2-sol:medium)"]
  end

  subgraph AGY["Antigravity CLI (agy 1.5.25)"]
    AGY_BIN["~/.local/bin/agy (standalone binary)"]
    AGY_LIVE_SL["~/.gemini/antigravity-cli/statusline.sh"]
    AGY_SET["~/.gemini/antigravity-cli/settings.json (local)"]
    AGY_CFG["~/.gemini/config/config.json (local)"]
    AGY_AGENTS["~/.gemini/config/agents/ (not created yet)"]
    AGY_WS_AGENTS[".agents/agents/ (not created yet)"]
  end

  HN --> OMP_BIN
  OMP_NIX --> OMP_BIN
  OMP_CFG --> OMP_LIVE_CFG
  OMP_LIVE_CFG --> OMP_OVERRIDES
  AGMD --> OMP_LIVE_AG
  AGMD --> U_AGMD
  SKILLS --> U_SKILLS
  U_SKILLS --> OMP
  U_SKILLS --> AGY
  OMP_AGENTS --> OMP_CUSTOM

  AGY_SL --> AGY_LIVE_SL
```

## 2. Subagent Discovery & Configuration Model

Both tools use Markdown files with YAML frontmatter for custom subagents, but they split configuration responsibilities differently.
`omp` centralizes per-subagent model and effort overrides in `config.yml`, while agent `.md` files declare name, description, tools, and prompt.
`agy` puts model tier, tool allowlists, execution policy, MCP servers, and skill dependencies directly inside each agent's YAML frontmatter, and also supports creating transient subagents at runtime with `define_subagent`.

```mermaid
flowchart TD
  subgraph AGY_MODEL["Antigravity (agy) Subagent Sources"]
    direction TB
    A_BUILTIN["Built-in Subagents: self, research, image-generator, browser"]
    A_STATIC["Static Markdown + YAML Frontmatter"]
    A_WS[".agents/agents/name.md (workspace)"]
    A_GLOB["~/.gemini/config/agents/name.md (global)"]
    A_PLUG["plugins/plugin_name/agents/ (plugin)"]
    A_DYN["Runtime: define_subagent + invoke_subagent"]
    A_ORCH["Multi-Agent Orchestrators: /swarm, /run-workflow, /boost, /teamwork"]

    A_STATIC --> A_WS
    A_STATIC --> A_GLOB
    A_STATIC --> A_PLUG
  end

  subgraph OMP_MODEL["Oh My Pi (omp) Subagent Sources"]
    direction TB
    O_BUILTIN["Built-in Task Agents: task, scout, sonic, reviewer, security-reviewer"]
    O_STATIC["Custom Markdown + YAML Frontmatter"]
    O_GLOB["~/.omp/agent/agents/browser_debugger.md & verifier.md"]
    O_CFG["Central Model Routing: home/.omp/agent/config.yml"]
    O_ROLES["modelRoles: default (gpt-6.2-sol), smol (gpt-6-luna)"]
    O_OVER["task.agentModelOverrides (all 7 roles pinned to gpt-6.2-sol:medium)"]

    O_STATIC --> O_GLOB
    O_CFG --> O_ROLES
    O_CFG --> O_OVER
    O_OVER -.-> O_BUILTIN
    O_OVER -.-> O_GLOB
  end
```

## 3. Antigravity Subagent Lifecycle & Execution Architecture

Unlike simple one-shot subagent calls, Antigravity subagents run as persistent, asynchronous background conversations.
Each subagent starts with a clean context window (no parent chat history), inherits the parent's sandbox and permission boundaries, and can be re-awakened later while retaining its own prior turns.

```mermaid
stateDiagram-v2
  [*] --> Running: invoke_subagent(TypeName, Role, Prompt, Workspace, Model)

  state Running {
    [*] --> Executing
    Executing --> AwaitingApproval: Tool needs user auth
    AwaitingApproval --> Executing: Alt+J (Detail View) or Ctrl+K (Fast-path approve)
  }

  Running --> Idle: Task complete (sends result message to parent)
  Idle --> Running: send_message or @agent:role (retains prior context)
  Running --> Killed: Stop / manage_subagents(kill)
  Idle --> Killed: manage_subagents(kill)

  Killed --> [*]: Worktree cleaned up (JSONL transcript preserved)
```

### Antigravity Workspace & Nesting Mechanics

```mermaid
sequenceDiagram
  participant User as User (/agents, Alt+J, Ctrl+K)
  participant Parent as Parent Agent
  participant Sub as Subagent (Depth <= 10)
  participant WT as Workspace (inherit | share | branch)

  Parent->>Sub: invoke_subagent(TypeName, Role, Prompt, Workspace, Model)
  Sub->>WT: Attach to parent dir, shared copy, or isolated Git worktree
  Sub-->>User: Statusline updates running subagent count
  alt Tool requires approval
    Sub-->>User: Permission bubbles up to CLI prompt bar
    User->>Sub: Approve via Ctrl+K (inline) or Alt+J (detail view)
  end
  Sub->>Parent: Result message on completion (subagent enters Idle)
  opt Follow-up work
    Parent->>Sub: send_message(conversationId, Message)
    Note over Sub: Auto-wakes with full prior context
  end
  Parent->>Sub: manage_subagents(kill)
  Sub->>WT: Remove temporary share/branch worktree
```

## 4. Side-by-Side Comparison

| Dimension | Antigravity (`agy` 1.5.25) | Oh My Pi (`omp` 19.3.0) |
| :--- | :--- | :--- |
| **Binary ownership** | Standalone self-updating binary at `~/.local/bin/agy` | Nix-built binary (`nix/packages/oh-my-pi.nix`) linked to `~/.local/bin/omp` |
| **Dotfiles-managed config** | `statusline.sh`, shared `AGENTS.md`, shared `~/.agents/skills/` | `home/.omp/agent/config.yml`, `home/AGENTS.md`, shared `~/.agents/skills/` |
| **Global custom agent path** | `~/.gemini/config/agents/<name>.md` or `.../agents/<name>/agent.md` (currently absent) | `~/.omp/agent/agents/<name>.md` (currently `browser_debugger.md`, `verifier.md`, untracked) |
| **Project custom agent path** | `.agents/agents/<name>.md` or `.agents/agents/<name>/agent.md` | Project agent/skill discovery when enabled (`enableAgentsProject: true`) |
| **Built-in subagents** | `self`, `research`, `image-generator`, `browser` (via `/browser`) | `task`, `scout`, `sonic`, `reviewer`, `security-reviewer` |
| **Custom agent YAML keys** | `name`, `description`, `tools` (YAML list), `mainAgent`, `subagent`, `model`, `commandExecutionPolicy`, `mcpServers`, `skills`, `plugins` | `name`, `description`, `tools` (comma-separated string) |
| **Model & effort routing** | Per-agent frontmatter or `invoke_subagent` tier (`inherit`, `flash_lite`, `flash`, `pro`) | Centralized `modelRoles` + `task.agentModelOverrides` in `config.yml` (`provider/model:effort`) |
| **Dynamic runtime agents** | `define_subagent` creates transient session-scoped agent types | Static built-in + `.md` agent definitions |
| **Workspace isolation** | Per-invocation `inherit`, `share` (working copy), or `branch` (isolated Git worktree) | Shares workspace unless orchestrated externally |
| **Lifecycle & messaging** | Async background threads; `Running` / `Idle` (auto-wakes via `send_message` or `@name`) / `Killed`; max nesting depth 10 | Task subagent invocation with coordinator handoff; `--restore` resumes interrupted subagents |
| **Monitoring & approvals** | `/agents` panel, `Alt+J` jump to approval, `Ctrl+K` inline approve, `statusline.sh` running count | Integrated TUI task activity (`display.toolActivity: hidden` in `config.yml`) |
| **Higher-level orchestration** | Built-in `/swarm`, `/run-workflow` (Python), `/boost`, `/teamwork` | Coordinator delegation via task agents and skills |

## 5. Translating an OMP Agent to Antigravity

Your local `~/.omp/agent/agents/verifier.md` currently looks like this:

```markdown
---
name: verifier
description: Independently check acceptance claims against execution and evidence without repairing application code.
tools: read, find, grep, glob, bash
---

Start from the assigned requirements, claims, permitted checks, and current repository state.
...
```

To expose the same role in Antigravity (either globally at `~/.gemini/config/agents/verifier.md` or per-repo at `.agents/agents/verifier.md`), translate the frontmatter to Antigravity's schema and exact tool names:

```markdown
---
name: verifier
description: Independently check acceptance claims against execution and evidence without repairing application code.
tools:
  - read_file
  - run_command
  - send_message
mainAgent: false
subagent: true
model: inherit
commandExecutionPolicy: sandbox
---

# System Prompt
Start from the assigned requirements, claims, permitted checks, and current repository state.
...
```

Key translation details to watch for in Antigravity:

- **Exact tool names matter**: Antigravity currently has a known issue where an unmapped or misspelled tool name in `tools` can cause a subagent to hang, so use exact AGY tool names (for example `read_file`, `edit_file`, `write_file`, `run_command`, `send_message`) instead of OMP's `read, find, grep, glob, bash`.
- **YAML list vs CSV**: Antigravity expects `tools` as a YAML list (`string[]`), whereas OMP accepts a comma-separated string.
- **Visibility flags**: Setting `subagent: true` and `mainAgent: false` keeps the role callable via `invoke_subagent` without cluttering the primary chat agent picker in `/agents`.
- **Dotfiles tracking gap**: Right now, `~/.omp/agent/agents/browser_debugger.md` and `~/.omp/agent/agents/verifier.md` exist only locally outside Git, and `~/.gemini/config/agents/` does not exist yet.
  If you want reproducible subagents across both tools, you can track them in `dotfiles/home/` and wire symlinks in `home.nix` the same way `home/.omp/agent/config.yml` and `home/.gemini/antigravity-cli/statusline.sh` are wired today.
