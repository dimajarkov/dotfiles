# Interactive Authentication

Use this procedure whenever a command requires a password, `sudo`, interactive login, MFA, or browser/device authorization.
Run the command in the user's **current** environment instead of switching apps unnecessarily.

## 1. Pick the active environment

Choose the first environment that matches the active session:

- **Orca** (`ORCA_*` environment variables present, or the user is working in Orca):
  Open a visible Orca terminal tab (`orca terminal create --worktree active --title "<name>" --command "<cmd>" --keep-open`) via the `orca-cli` skill.
- **Herdr** (`HC_TERMINAL_ID` present, or the user is working in Herdr):
  Inspect the window (`herdr-app ls` / `herdr-app status`) and open a sibling pane (`herdr-app do terminal.open` with `"place": "right"` and explicit `"name"` and `"argv"`) via the `herdr-app` and `herdr-core` (`hc`) skills.
- **Rex** (working in Rex):
  Open a dedicated Rex terminal tab or pane via the `rex` skill.
- **No managed terminal UI available**:
  Explain the limitation, give the user the exact command and working directory to run manually, and resume after they share the non-sensitive result.

## 2. Hand off authentication safely

- Tell the user which tab or pane to open, what command is running, and what authentication step needs their attention.
- Let the user enter secrets and approve authentication directly.
- Never request credentials in chat, pass secrets through tool calls, or capture or repeat passwords, tokens, MFA codes, or recovery codes.

## 3. Verify after authentication

- Keep the original command running while the user authenticates, then inspect only its non-sensitive output and exit status before continuing.
- Treat authentication success as login confirmation only, never as proof that the underlying command succeeded or as authorization for unrelated privileged actions.
