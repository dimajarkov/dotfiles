# Orca Learning Curriculum

Curated progression from first launch to advanced multi-agent workflows. Every slug maps to `https://orca.dev/docs/<slug>` (human) and `https://orca.dev/docs/raw/<slug>` (raw Markdown). For topics outside this list, fetch `https://orca.dev/docs/llms.txt`.

## Track 1: Core Mental Model & First Session
- **What Orca is & how it fits**: `index` (`https://orca.dev/docs/raw`)
- **First 3-agent parallel session**: `first-session`
- **Isolated git worktrees**: `model/worktrees`
- **Tabs, panes & split layouts**: `model/tabs-panes-splits`
- **Fast navigation (`Cmd-P`, `Cmd-J`)**: `model/quick-open`, `recipes/jump-worktrees`
- **Session restore & notifications**: `model/session-restore`, `notifications`, `activity`

## Track 2: Agent Workflows & Review Loop
- **Supported agents & Chat UI**: `agents/supported`, `agents/native-chat`, `agents/antigravity`
- **Racing agents in parallel**: `recipes/parallel-agents`
- **Line-by-line AI diff review & annotations**: `review/diff-viewer`, `review/annotate-ai-diff`, `recipes/review-ai-diff`
- **Attribution, commit & GitHub/Linear/Jira**: `review/attribution`, `review/commit-push`, `review/github`, `review/linear`
- **Built-in browser & Design Mode**: `browser/overview`, `browser/design-mode`, `recipes/design-mode-fix`

## Track 3: Project Setup, Secrets & Environments
- **Worktree setup (`orca.yaml` & `.worktreeinclude`)**: `model/orca-yaml`
- **Environment variables & secrets (keychain, 1Password, AWS)**: `model/secrets-and-environment`
- **Multi-repo projects & task folders**: `model/multi-repo-projects`
- **Agent hooks, memory (`AGENTS.md`) & MCP servers**: `agents/hooks-memory`, `agents/mcp-servers`
- **Per-workspace disposable environments (VMs/sandboxes/containers)**: `ways-to-run` + local `orca skills get orca-per-workspace-env`

## Track 4: Orca CLI, Skills & Multi-Agent Orchestration
- **Orca CLI overview & reference**: `cli/overview`, `cli/reference`
- **Orca skills registry**: `cli/skills`
- **Multi-agent orchestration (Runs, Tasks, Workers, DAGs)**: `cli/orchestration` + local `orca skills get orchestration`
- **Scheduled automations & worktree checkpoints**: `cli/automations`, `cli/worktree-checkpoints`
- **Computer use**: `cli/computer-use` + local `orca skills get computer-use`

## Track 5: Remote Compute, Mobile & Bots
- **SSH worktrees**: `ssh`, `recipes/remote-worktrees`
- **Remote Orca Servers (`orca serve`, Tailscale)**: `remote-servers`
- **Mobile companion (iOS/Android)**: `mobile`
- **Bots (always-on teammates, schedules, Slack/GitHub/Linear)**: `bots`, `bots/use-cases`, `bots/connectors`, `bots/security`
