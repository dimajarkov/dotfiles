# dotfiles

Watch the walkthrough: https://youtu.be/5N-okeDdIuI

My personal Mac setup, managed with nix-darwin and home-manager.
One repo, one command, and a fresh Mac ends up configured the same way every time.

## Contributing / Using This Repo

These are my personal dotfiles, shared publicly so people can read them, learn from them, and fork them freely.
Feature requests and pull requests are not accepted here, and PRs are auto-closed.
If you find a bug, please open a GitHub Issue using the bug report template.

## What you get

Running the switch builds:

- System settings (dark mode, key repeat, dock, Finder, trackpad)
- Homebrew apps (casks and CLI tools)
- Nix user packages (ripgrep, fd, fzf, jq, lazygit, Neovim, Hack Nerd Font)
- Shell (zsh, aliases, starship prompt)
- Editor (Neovim follows macOS appearance: GitHub Dark Default and GitHub Light Default)
- Terminals (WezTerm and Ghostty follow system appearance: Catppuccin Mocha dark, Latte light)
- [SketchyBar](docs/sketchybar.md) (Catppuccin status bar with AeroSpace workspaces, active app, volume, battery, and clock)
- Agent configs (Claude, Codex, opencode all share one AGENTS.md)

## Prerequisites

- Apple Silicon Mac, by default.
- Intel Mac: change one line.
  In `configuration.nix`, set `nixpkgs.hostPlatform = "x86_64-darwin";` (the comment right there tells you the same thing).

## Fresh-machine setup

On a brand new Mac, from a bare clone of this repo:

```sh
git clone https://github.com/dimajarkov/dotfiles.git
cd dotfiles
```

Before you run it: review "Make it yours" below.
Change the host label or CPU architecture if needed, and read the Homebrew cleanup warning.
`bootstrap.sh` applies the config to your machine, so do this first.

```sh
./bootstrap.sh
```

`bootstrap.sh` does four things, in order:

1. Installs Determinate Nix, if it isn't already installed.
2. Symlinks this repo to `~/.dotfiles`.
   This has to happen before the first build, because `home.nix` points at config files through `~/.dotfiles`.
3. Checks the `user` configured in `flake.nix` against your actual macOS username, and offers to fix it for you if they differ.
4. Runs the first `darwin-rebuild switch`.
   It fetches the `darwin-rebuild` tool from the nix-darwin 26.05 release branch, then applies this repo's locked flake config.

After that, `darwin-rebuild` exists and you're on the normal workflow below.

### Validate without applying

Once Nix is installed (`bootstrap.sh` step 1 handles that), you can check that the config builds without touching your system - handy when you have edited something:

```sh
nix flake check --no-build
nix build .#darwinConfigurations.mac.system --dry-run
```

If you renamed the host label in "Make it yours", substitute your label for `mac` in these commands.

## Daily use

Edit the config files in place, then apply:

```sh
./rebuild.sh
```

That's it.
No separate build-and-copy step.

For the `ci-runner` account reached through Herdr's saved Yuri machine, use the
[worker account profile](docs/herdr-worker.md) instead of the desktop system rebuild.
It reuses the development configuration without changing Yuri's desktop or Homebrew packages.
Orca and Herdr worktrees on `dmitris-macbook-pro` live on the external OWC Envoy Ultra SSD; see [external worktree storage](docs/worktree-external-storage.md) for the symlink contract, drive-safety rules, and Tailscale topology.

### Browser

Search (`/Applications/Search.app`) is the daily-driver browser for personal browsing and everyday web use.
It is installed directly rather than declared as a Homebrew cask in `configuration.nix`, and macOS default-browser selection is a per-user setting outside Nix.
Isolated Chrome / Chrome for Testing remains reserved for approved application testing and QA, as noted in `home/AGENTS.md`.
Press `Cmd-K` from any page to search and switch to an open tab; you can also enable "⌘T finds your open tabs" in Search's settings if you want `Cmd-T` to prioritize matching open tabs before opening a new one.

### Local video playback

IINA is declared in `configuration.nix` as a Homebrew cask.
Use Homebrew for IINA updates; keep QuickTime Player and TV installed for their other features.
The desktop user's local video defaults are IINA for MP4, M4V, MOV, MKV, WebM, AVI, MPG/MPEG, FLV, WMV, OGV, 3GP/3G2, MTS/M2TS and VOB.
Audio-file associations and browser/streaming defaults are unchanged.
File associations are macOS per-user settings, not applied by the Nix rebuild.
On a fresh Mac, select a file of each video type in Finder, open Get Info, choose IINA under Open with, and click Change All.
Avoid IINA's blanket all-media association option if audio defaults should stay unchanged.

### Ghostty trial

Ghostty and WezTerm are both declared Homebrew casks; keep WezTerm installed while trying Ghostty.
Launch Ghostty from Applications or with `open -a Ghostty`.
Its config lives in `home/.config/ghostty/config.ghostty`, linked by Home Manager to `~/Library/Application Support/com.mitchellh.ghostty/config.ghostty`.
It uses Hack Nerd Font Mono at 14 points, Catppuccin light/dark themes, 98% background opacity, and a hidden title bar.
Option-1 through Option-5 switch tabs; Cmd-Shift-V sends terminal image paste, while Cmd-V remains normal text paste.
Shift-PageUp and Shift-PageDown are forwarded to terminal applications.
Use Cmd-Shift-P for Ghostty's command palette; WezTerm's custom theme picker and cycling shortcuts are not ported.
Global app-switching shortcuts are unchanged during the trial.

[Rex](https://www.superlogical.com/updates/public-testing-beginning) is a separate terminal/multiplexer, not a Ghostty plugin.
As checked on 2026-11-17, its macOS beta requires an invitation through Superlogical's mailing list.
Rex is not installed or declared here until an official download is available.

#### Plannotator in Rex

Install the Rex-compatible `plannotator-tui` package with `nix profile add .#plannotator-tui` from this repository.
It is separate from the browser-based `plannotator` CLI.

From a coding agent running inside Rex, invoke **Rex Review** to open the current worktree's uncommitted changes in a Plannotator TUI pane immediately to the right.
Use `/skill:rex-review` in OMP or Pi, `/rex-review` in Claude Code, or `$rex-review` in Codex.
Pass a base or commit to review committed work, or ask to review the latest assistant reply instead of the diff.
The skill uses the native Rex launcher and does not require the optional keybindings below.

From a Rex terminal, run `plannotator-tui rex install` and add `require("plannotator.annotate").setup{}` to `~/.config/rex/init.lua`.
For `Tab` then `a` to annotate pane output and `Tab` then `Shift+O` to pick an agent reply, add `rex.bind("tab>a", "annotate_terminal")` and `rex.bind("tab>shift+o", "annotate_last")` after setup.
Run `rex config reload`; rerun the module installer after upgrading `plannotator-tui`.
To open just a pane-output review immediately to the right without changing other reviews, use `plannotator-tui rex terminal --placement split` from the source pane's shell, or use that launcher with `--block` in a custom Rex action.

In the review, select text, press `c`, and press `Enter` to save the comment.
Press `E` to send saved comments to the named agent.
Rex reviews a snapshot of recent terminal output, not a selection in the live terminal.

### LazyGit diffs

In Neovim, `Space g g` opens LazyGit in its own tab, using the current working directory.
LazyGit accepts input immediately; use `1` through `5` to focus its panels.
Press `q` in LazyGit to exit, or press `Ctrl+\` then `Ctrl+n` to leave terminal mode and use `gt` / `gT` to switch tabs.

`home/.config/lazygit/config.yml` is live-linked into LazyGit's macOS config directory.
Restart LazyGit after editing it; no rebuild is needed.
Diffs use Delta with Catppuccin Mocha syntax colors, subtle added/removed backgrounds, word-level emphasis, and explicit `+`/`-` markers.
Unified diffs omit the line-number gutter so long lines can wrap across the full pane without running underneath a separator.
The sidebar uses a quarter of the width and expands the focused panel vertically.
Delta receives the actual diff-pane width and uses four-space tabs.
Press `+` to enlarge the focused panel and `_` to shrink it again.
Line staging keeps LazyGit's native diff view.

### Voice dictation

[Handy](https://github.com/cjpais/Handy) is installed through the Homebrew `handy` cask declared in `configuration.nix`.
After applying the config, launch Handy, grant Microphone and Accessibility permissions, download a transcription model, and configure your recording shortcut.
Speech transcription runs locally.

### Vorssaint

[Vorssaint](https://github.com/vorssaint/vorssaint-utils) is installed through the Homebrew `vorssaint` cask declared in `configuration.nix`.
Configure Screen Capture, Volume Mixer, Keep Awake, and Dynamic Island with AI Agents in the app, with launch at login enabled.
Keep Window Layout and unrelated features disabled to preserve the existing window-management setup.
Agent monitoring supports the app's documented integrations, not Oh My Pi or Herdr-wide tracking.
Feature selections and macOS screen/audio permissions are configured locally, not managed by Nix.

## Make it yours

This repo is mine.
If you clone it, review these before you run `bootstrap.sh`:

- **Username**: run `./bootstrap.sh` (it detects your macOS username and offers to set it) OR change the single `user = "dmitrijarkov"` line in `flake.nix`.
  Everything else (`configuration.nix`, `home.nix`, home directory paths) is threaded from that one variable.
- **Host label** `"mac"`, in three places: `flake.nix` (the `darwinConfigurations."mac"` name), `rebuild.sh:5` (the `#mac` at the end of the flake reference), and `bootstrap.sh`'s first-switch command (also `#mac`).
  All three have to match.
- **CPU architecture**, `hostPlatform` in `configuration.nix` (see Prerequisites above).

**Git identity:** `home.nix` sets my git name and email declaratively.
Before applying this config, replace both values with your own identity or remove them and configure Git separately.

```nix
programs.git = {
  enable = true;
  settings = {
    user.name = "Your Name";
    user.email = "you@example.com";
  };
};
```

**Homebrew cleanup warning:** `configuration.nix` sets `homebrew.onActivation.cleanup = "zap"`.
That means every time you switch, Homebrew removes any package or cask on your machine that isn't listed in the `brews` and `casks` arrays in `configuration.nix`.
If you already have Homebrew stuff installed that isn't in that list, the first switch will uninstall it.
Read through `brews` and `casks` before you run `bootstrap.sh` or `rebuild.sh` for the first time, and add anything you want to keep.

**About `herdr`:** Homebrew installs the original upstream `herdr` formula from homebrew-core.
The custom Pi interactive-subagents package is disabled because upstream Herdr lacks its required managed job and cooperative Pi control APIs.
Pi itself remains Nix-managed and works without that package.
[Oh My Pi](docs/oh-my-pi.md) is also Nix-managed as `omp`, with its own configuration and credentials plus the shared agent instructions and skills.
See [Herdr installation history](docs/agents/herdr-compatible-installation.md) for the former fork and rollback context.

**Herdr mobile:** The phone app uses `herdr-core`, not the separate Herdr TUI server installed by Homebrew.
The signed upstream macOS installer owns `~/.local/bin/herdr-core` and its `hc` alias, backed by `~/.local/share/herdr-core/active/Herdr Core.app`.
This is intentionally upstream-managed rather than Nix-managed to preserve the signed app bundle and its macOS privacy identity.
To install, download and inspect `https://releases.herdr.dev/core/install.sh`, then run the saved script with `/bin/sh`; update with `hc update`.
Use `hc server status` to inspect the runtime and `hc run --bg <program>` to start a terminal accessible from the phone over SSH.
Existing Herdr TUI sessions do not appear in core, and installing core does not migrate or stop them.

**Heads-up:**

- `home/AGENTS.md` is my personal agent policy, and `home.nix` installs it for Claude, Codex, and opencode.
  If you clone this repo, you'd silently inherit my agent instructions - edit or delete `home/AGENTS.md` if you don't want that.
- The `cc` and `co` shell aliases in `home.nix` are high-agency shortcuts: `claude --dangerously-skip-permissions` and `codex --sandbox workspace-write --ask-for-approval on-request`.
  They're convenient for me, but know what they do before you use them.
  The feature-only Codex launcher translates a stale `--full-auto` option to those supported flags only when it is an option, not after `--` or as another option's value; it preserves the user's other arguments.

## Automatic Hunk review

Fresh interactive Pi and Codex sessions in Git checkouts inside compatible Herdr 0.9.3 or newer can open one persistent Hunk review beside the coding session when its first change is observed.
The default review shows the latest completed response; cumulative review, saved comments, and explicit feedback to the original native session remain available separately.
See the [review workflow](docs/hunk-turn-review-workflow.md) and [feature-only installation](docs/hunk-turn-review-installation.md).
Install this profile through its dedicated installer rather than a broader system rebuild.
Native Codex hook approval and direct human confirmation of terminal appearance remain separate acceptance steps.

## Repo tour

- `flake.nix` - the entry point.
  Wires up nixpkgs, nix-darwin, home-manager, and nix-homebrew, and declares the `mac` machine.
- `configuration.nix` - system-level config: macOS defaults, Homebrew.
- `home.nix` - user-level config: shell, packages, prompt, and the symlinks described below.
- `rebuild.sh` - re-applies the config after the first switch.
  Run this every time you make a change.
- `home/` - the actual config files that get symlinked into place (Hammerspoon, Neovim, WezTerm, Ghostty, herdr, Claude settings, the shared `AGENTS.md`).

## How the symlinks work

The files under `home/` are the real files - editing them here is editing your live config, no rebuild needed to see the change in your editor.
`home.nix` uses `mkOutOfStoreSymlink` to point paths like `~/.config/nvim` straight at `home/.config/nvim` in this repo, so the two never drift out of sync.
You only run `./rebuild.sh` when you change something that isn't just a symlinked file, like a package list or a system default.

## Agent skills

Home Manager links `~/.agents/skills` as one writable directory to `home/.agents/skills` in this repo.
Previously, only `browser-routing` and `one-bin` were linked individually, so other skills installed under `~/.agents/skills` were not tracked here.
New skill installs and edits through `~/.agents/skills` now land in the repo immediately and appear in Git status.
Runtime metadata such as `~/.agents/.skill-lock.json` and other files at the `~/.agents` root are not moved into the repo by this link.

Home Manager runs a read-only migration preflight before its file-collision checks, then repeats the validation and performs the cutover after its write boundary and before linking the new generation.
If Home Manager defines `DRY_RUN`, even with an empty value or `0`, the cutover remains read-only.
The migration checks that every non-cache local file and directory is represented in the canonical repo directory, including file contents and executable bits.
It accepts skills-root child links that resolve to their matching canonical directories, including the old Home Manager links; other non-cache local symlinks, including nested symlinks, are refused.
It preserves the complete original directory in a unique sibling backup and never deletes backups.
Moving an existing directory requires macOS's atomic no-overwrite rename; other platforms refuse that cutover without moving the original directory.
Only `.pyc`, `.pyo`, `__pycache__`, and `.DS_Store` are excluded from validation; backups retain them too.
Compiled `.pyd` extensions are validated as regular data, not ignored as cache.
The single root `~/.agents/skills` Home Manager target uses `force = true` because the validated cutover creates an out-of-store directory link that Home Manager cannot recognize as one of its generation links.
The migration refuses divergent or missing local data, unrelated root symlinks, and recursive paths, and never overwrites concurrently created paths.
Preview the migration directly before running the same command without `--dry-run` to apply it:

```sh
python3 nix/migrate-agent-skills.py "$HOME/.agents/skills" "$HOME/.dotfiles/home/.agents/skills" --dry-run
```

Run the subprocess behavior tests with:

```sh
python3 tests/agent-skills.py
```

## Notes

The first time you launch `nvim`, Neovim's built-in `vim.pack` clones the configured plugins from GitHub.
That needs network access once; after that it's offline.
Neovim uses GitHub Dark Default in macOS dark mode and GitHub Light Default in light mode, with opaque backgrounds for readable contrast.
It reads the macOS appearance at startup, on focus, and every two seconds while open, without blocking editing or requiring a terminal theme notification.
A manual colorscheme selection (`<leader>fc`) lasts until the system appearance changes.
On non-macOS hosts, Neovim selects the palette using its `background` option, including terminal-driven changes.
WezTerm and Ghostty independently follow system appearance with Catppuccin Mocha and Latte.

Herdr's desktop tab row is at the bottom, with the session name at the right.
Inside Neovim, `:tabedit <file>` opens a tab page, and `gt` / `gT` switch between them.
The top tabline appears with two or more Neovim tab pages and labels each page with its focused buffer.
The tab styling follows the editor's light or dark palette without changing the Herdr prefix.

Use `Space d v` to toggle the CodeDiff review, `Space d h` for file history, and `Space d H` for repository history.
The review opens a tree with line counts and previews files as you move, while the diff folds unchanged regions with eight lines of context.
Use `gc` inside the diff to toggle compact mode.
`Space r m` and `Space r h` still compare the working tree to `main` and `HEAD~1`, and debug hover is now `Space d k`.
After pulling a changed CodeDiff pin on an existing installation, run `:lua vim.pack.update({ 'codediff.nvim' }, { target = 'lockfile' })`, confirm the update, then restart Neovim.

Read a saved Markdown buffer with `:Glow` or `<leader>mp` (Space, M, P).
The preview runs Glow's interactive reader in a real terminal, using Glow's configured colors and width; scroll with the trackpad, mouse wheel, or `j`/`k`, and press `q` to return to the document and its original cursor position.
Inside Herdr, click a local file reference in the preview to open a new pane on the right, leaving the original preview open.
Markdown files open in Neovim with `:Glow`; other files open in the editor, honoring `:line` suffixes.
This supports plain paths, code-styled paths (including spaces and wrapped paths), and inline Markdown links to local files.
Relative paths resolve from the source document's directory, then its Git root, then Neovim's working directory; missing files and web URLs do not create panes.
The embedded reader disables Glow's legacy high-performance viewport to avoid blank or duplicated content when opening short files.
Restart Neovim after changing its configuration; no rebuild is needed for these symlinked files.
Glow 2.1.2 carries a local content-caching backport in `nix/patches/glow-resize.patch` to prevent blank previews when shrinking the terminal.
Run `./rebuild.sh` to activate Glow package changes, then close any existing preview and reopen it with `:Glow`.

After launching Neovim once to install the plugins, run the Neovim regression tests from the repo root:

```sh
nvim --headless -u NONE -l tests/nvim-appearance.lua
python3 tests/nvim-appearance-tui.py # macOS: full TUI against the real system appearance
python3 tests/nvim-glow-tui.py # trackpad scrolling, visible content/colors after resizes, and returning to the source buffer
nvim --headless -u NONE -l tests/nvim-glow-references.lua # reference resolution and safe Herdr commands
python3 tests/nvim-glow-herdr.py # real clicks through an isolated Herdr TUI, right-hand panes, and automatic Glow
```

The Lua tests exercise both palettes, live changes, failure recovery, reload safety, and non-macOS behavior without changing the system appearance.

## License

This repo is licensed under MIT No Attribution.
See `LICENSE`.
