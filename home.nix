args@{ config, pkgs, user, ... }:

let
  hunkTurnReviewProfile = args.hunkTurnReviewProfile or null;
  bashDarwinInteractive = args.bashDarwinInteractive or (pkgs.callPackage ./nix/packages/bash-darwin-pipes.nix {});
  dotfiles = "${config.home.homeDirectory}/.dotfiles";
  backpassCli = pkgs.callPackage ./nix/packages/backpass-cli.nix {};
  piUpstream = pkgs.callPackage ./nix/packages/pi-coding-agent.nix {};
  ohMyPi = pkgs.callPackage ./nix/packages/oh-my-pi.nix {};
  piRules = pkgs.callPackage ./nix/packages/pi-claude-rules.nix {};
  hunkReview = pkgs.callPackage ./nix/packages/hunk.nix {};
  glowReader = pkgs.callPackage ./nix/packages/glow.nix {};
  hunkCommand = if hunkTurnReviewProfile != null then hunkTurnReviewProfile else pkgs.writeShellApplication {
    name = "hunk";
    text = ''
      if (( $# == 0 )); then
        set -- diff
      fi
      exec ${hunkReview}/bin/hunk "$@"
    '';
  };
  hunkTurnReviewEnvironment = pkgs.lib.optionalString (hunkTurnReviewProfile != null) ''
    if [[ -r "$HOME/.config/hunk-turn-review/session-env.sh" ]]; then
      . "$HOME/.config/hunk-turn-review/session-env.sh"
    fi
  '';
in {
  imports = [ ./nix/modules/chrome-for-testing.nix ];

  home.username = user;
  home.homeDirectory = "/Users/${user}";
  home.stateVersion = "24.11";

  home.packages = with pkgs; [
    (pkgs.callPackage ./nix/packages/codex.nix {})
    backpassCli
    btop
    codebook
    delta
    python313Packages.debugpy
    entr
    fd
    fzf
    glowReader
    git-lfs
    hunkCommand
    jq
    lazygit
    lua-language-server
    neovim
    nerd-fonts.hack
    nodejs_22
    poppler-utils
    ripgrep
    ruff
    starship
    tree-sitter
    ty
    uv
    zoxide
  ] ++ pkgs.lib.optional (hunkTurnReviewProfile == null) bashDarwinInteractive;

  home.sessionPath = [
    "/opt/homebrew/bin"
    "${config.home.homeDirectory}/.local/bin"
    "${config.home.homeDirectory}/.npm-global/bin"
    "${config.home.homeDirectory}/.bun/bin"
  ];
  home.sessionVariables = {
    EDITOR = "nvim";
  };
  fonts.fontconfig.enable = true;

  programs.sketchybar = {
    enable = true;
    package = pkgs.callPackage ./nix/packages/sketchybar.nix {};
    extraPackages = [ pkgs.python3 ];
  };
  launchd.agents.sketchybar-aerospace = {
    enable = config.programs.sketchybar.service.enable;
    config = {
      ProgramArguments = [
        "${pkgs.python3}/bin/python3"
        "${dotfiles}/home/.config/sketchybar/plugins/workspaces.py"
        "watch"
      ];
      EnvironmentVariables = {
        PATH = "${config.programs.sketchybar.finalPackage}/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin";
        PYTHONDONTWRITEBYTECODE = "1";
      };
      ProcessType = "Background";
      KeepAlive = true;
      RunAtLoad = true;
      ThrottleInterval = 5;
      StandardErrorPath = "${config.home.homeDirectory}/Library/Logs/sketchybar/aerospace.err.log";
      StandardOutPath = "${config.home.homeDirectory}/Library/Logs/sketchybar/aerospace.out.log";
    };
  };
  home.activation.sketchybarLogDirectory = config.lib.dag.entryBetween
    [ "setupLaunchAgents" ] [ "writeBoundary" ] ''
      run ${pkgs.coreutils}/bin/mkdir -p "${config.home.homeDirectory}/Library/Logs/sketchybar"
    '';

  programs.git = {
    enable = true;
    lfs.enable = true;
    settings = {
      user.name = "dimajarkov";
      user.email = "dmitri@arenacrm.com";
      color.ui = true;
      core.editor = "nvim";
      # Share GitHub CLI's login across Git clients, including LazyGit.
      credential."https://github.com".helper = [
        ""
        "!/opt/homebrew/bin/gh auth git-credential"
      ];
      credential."https://gist.github.com".helper = [
        ""
        "!/opt/homebrew/bin/gh auth git-credential"
      ];
      pull.rebase = true;
      push.autoSetupRemote = true;
      rebase.updateRefs = true;
    };
    ignores = [
      "**/.claude/settings.local.json"
    ];
  };

  programs.zsh = {
    enable = true;
    enableCompletion = false;
    envExtra = ''
      export NOSYSZSHRC=1
      # Workaround for can1357/oh-my-pi#21562 on macOS (isolated file token storage + --app-data-dir).
      export PI_AGY_PATH="$HOME/.local/bin/omp-agy-wrapper"
    '' + hunkTurnReviewEnvironment;
    autosuggestion.enable = true;
    syntaxHighlighting.enable = true;
    history = {
      size = 10000;
      save = 10000;
      ignoreDups = true;
      share = true;
    };
    initContent = ''
      # Herdr may inherit NO_COLOR from an agent-launched server.
      # Interactive panes should use normal terminal colours by default.
      if [[ "''${HERDR_ENV:-}" == 1 ]]; then
        unset NO_COLOR
      fi

      mkdir -p "''${XDG_CACHE_HOME:-$HOME/.cache}/zsh"
      autoload -U compinit
      compinit -d "''${XDG_CACHE_HOME:-$HOME/.cache}/zsh/zcompdump"

      bindkey '^f' autosuggest-accept
      eval "$(zoxide init zsh)"

      awt() {
        local root="$HOME/dev/arena"
        local main="$root/arena-crm"
        local choice

        if [[ ! -d "$main" ]]; then
          print -u2 "awt: Arena CRM source checkout not found at $main"
          return 1
        fi

        local -a choices
        choices+=("$main")
        if (( $+commands[treehouse] && $+commands[jq] )); then
          while IFS= read -r worktree; do
            [[ -d "$worktree" ]] && choices+=("$worktree")
          done < <(cd -- "$main" && treehouse status --json 2>/dev/null | jq -r '.[].path')
        fi

        if (( $+commands[fzf] )); then
          choice=$(printf '%s\n' "''${choices[@]}" | awk '!seen[$0]++' | fzf --prompt='arena worktree> ' --height=40% --reverse) || return
        else
          select choice in "''${choices[@]}"; do
            [[ -n "$choice" ]] && break
          done
        fi
        [[ -n "$choice" ]] && cd -- "$choice"
      }

      awstack() {
        bun run dev:worktree -- --apps website,dash,os,api,webhooks,trigger
      }

      awseed() {
        bun run supabase:worktree seed-sean --login-only
      }

      awstatus() {
        bun run supabase:worktree status
      }

      # Workaround: agy 1.5.25 ignores SSH_TTY on macOS when Keychain is unlocked,
      # breaking omp's isolated file-based Antigravity CLI login and credential staging.
      omp() {
        AGY_CLI_FORCE_FILE_TOKEN_STORAGE=1 command omp "$@"
      }
    '' + hunkTurnReviewEnvironment;
    shellAliases = {
      ".." = "cd ..";
      add = "git add .";
      amend = "git commit --amend";
      h = "herdr";
      ha = "herdr";
      hl = "herdr session list";
      hn = "herdr --session";
      m = "git switch main";
      mst = "git switch master";
      pull = "git pull";
      push = "git push";
      pushf = "git push --force";
      rebasem = "git rebase -i main";
      rebasemst = "git rebase -i master";
      rebuild = "darwin-rebuild switch --flake ~/dotfiles#mac";
      reset = "git reset --soft HEAD^";
      cc = "claude --dangerously-skip-permissions";
      co = "codex --sandbox workspace-write --ask-for-approval on-request";
    };
  };

  programs.starship = {
    enable = true;
    settings = {
      add_newline = false;
      format = "$directory$git_branch$git_status$cmd_duration$line_break$character";
      character = {
        success_symbol = "[❯](purple)";
        error_symbol = "[❯](red)";
      };
      cmd_duration.format = "[$duration]($style) ";
    };
  };

  home.activation.preflightAgentSkills = config.lib.dag.entryBefore [ "checkFilesChanged" "checkLinkTargets" ] ''
    ${pkgs.python3}/bin/python3 ${./nix/migrate-agent-skills.py} \
      "${config.home.homeDirectory}/.agents/skills" \
      "${dotfiles}/home/.agents/skills" \
      --dry-run
  '';

  home.activation.migrateAgentSkills = config.lib.dag.entryBetween [ "linkGeneration" ] [ "writeBoundary" ] ''
    if [[ -v DRY_RUN ]]; then
      ${pkgs.python3}/bin/python3 ${./nix/migrate-agent-skills.py} \
        "${config.home.homeDirectory}/.agents/skills" \
        "${dotfiles}/home/.agents/skills" \
        --dry-run
    else
      ${pkgs.python3}/bin/python3 ${./nix/migrate-agent-skills.py} \
        "${config.home.homeDirectory}/.agents/skills" \
        "${dotfiles}/home/.agents/skills"
    fi
  '';

  home.activation.migrateLegacyPiFiles = config.lib.dag.entryBefore [ "checkFilesChanged" "checkLinkTargets" ] ''
    mcp_path="${config.home.homeDirectory}/.pi/agent/mcp.json"
    mcp_source="${dotfiles}/home/.pi/agent/mcp.json"
    if [ -f "$mcp_path" ] && [ ! -L "$mcp_path" ] && /usr/bin/cmp -s "$mcp_path" "$mcp_source"; then
      /bin/rm -- "$mcp_path"
    fi

    custom_header_path="${config.home.homeDirectory}/.pi/agent/extensions/custom-header.ts"
    if [ -f "$custom_header_path" ] && [ ! -L "$custom_header_path" ] && [ "$(
      ${pkgs.coreutils}/bin/sha256sum "$custom_header_path" | ${pkgs.coreutils}/bin/cut -d ' ' -f 1
    )" = "b100834e89b29978acfa4463d2ed98b3efe4f22c3fa3951d2de7c87ce8584b68" ]; then
      /bin/rm -- "$custom_header_path"
    fi

    for extension in browser web-fetch; do
      extension_path="${config.home.homeDirectory}/.pi/agent/extensions/$extension"
      extension_source="${dotfiles}/home/.pi/agent/extensions/$extension"

      if [ -L "$extension_path" ] && [ "$(/usr/bin/readlink "$extension_path")" = "$extension_source" ]; then
        migration_stage="$(/usr/bin/mktemp -d "$extension_path.migration.XXXXXX")"
        moved_runtimes=""
        for runtime in node_modules .profile .browsers; do
          if [ -e "$extension_source/$runtime" ]; then
            if /bin/mv -- "$extension_source/$runtime" "$migration_stage/$runtime"; then
              moved_runtimes="$runtime $moved_runtimes"
            else
              for moved_runtime in $moved_runtimes; do
                /bin/mv -- "$migration_stage/$moved_runtime" "$extension_source/$moved_runtime"
              done
              /bin/rmdir -- "$migration_stage"
              false
            fi
          fi
        done
        if ! /bin/rm -- "$extension_path" || ! /bin/mv -- "$migration_stage" "$extension_path"; then
          for moved_runtime in $moved_runtimes; do
            /bin/mv -- "$migration_stage/$moved_runtime" "$extension_source/$moved_runtime"
          done
          /bin/rmdir -- "$migration_stage"
          if [ ! -e "$extension_path" ]; then
            /bin/ln -s -- "$extension_source" "$extension_path"
          fi
          false
        fi
      fi

      if [ -d "$extension_path" ] && [ ! -L "$extension_path" ]; then
        migration_ready=1
        for file in .gitignore README.md index.ts jina-fallback.ts network-serialization.ts response-body.ts package.json package-lock.json; do
          file_path="$extension_path/$file"
          file_source="$extension_source/$file"
          if [ -e "$file_path" ] && [ ! -L "$file_path" ]; then
            if [ ! -f "$file_path" ] || [ ! -f "$file_source" ] || ! /usr/bin/cmp -s "$file_path" "$file_source"; then
              migration_ready=0
            fi
          fi
        done

        if [ "$migration_ready" -eq 1 ]; then
          for file in .gitignore README.md index.ts jina-fallback.ts network-serialization.ts response-body.ts package.json package-lock.json; do
            file_path="$extension_path/$file"
            file_source="$extension_source/$file"
            if [ -f "$file_path" ] && [ ! -L "$file_path" ] && [ -f "$file_source" ] && /usr/bin/cmp -s "$file_path" "$file_source"; then
              /bin/rm -- "$file_path"
            fi
          done
        fi
      fi
    done

    agents_path="${config.home.homeDirectory}/AGENTS.md"
    agents_source="${dotfiles}/home/AGENTS.md"
    if [ -f "$agents_path" ] && [ ! -L "$agents_path" ] && /usr/bin/cmp -s "$agents_path" "$agents_source"; then
      /bin/rm -- "$agents_path"
    fi
  '';

  home.activation.installPiExtensionDependencies = config.lib.dag.entryAfter [ "linkGeneration" ] ''
    export PATH="${pkgs.nodejs_22}/bin:$PATH"

    install_pi_extension_dependencies() {
      extension_path="$1"
      install_scope="all"
      post_install=""
      if [ "$#" -ge 2 ]; then
        install_scope="$2"
      fi
      if [ "$#" -ge 3 ]; then
        post_install="$3"
      fi
      lock_hash="$(${pkgs.coreutils}/bin/sha256sum "$extension_path/package-lock.json" | ${pkgs.coreutils}/bin/cut -d ' ' -f 1)"
      stamp_value="$lock_hash"
      if [ "$install_scope" = "production" ]; then
        stamp_value="production:$lock_hash"
      fi
      if [ -n "$post_install" ]; then
        stamp_value="$post_install:$stamp_value"
      fi
      stamp_path="$extension_path/node_modules/.home-manager-lock-hash"
      if [ ! -f "$stamp_path" ] || [ "$(/bin/cat "$stamp_path")" != "$stamp_value" ]; then
        if [ "$install_scope" = "production" ]; then
          ${pkgs.nodejs_22}/bin/npm ci --omit=dev --ignore-scripts --no-audit --no-fund --prefix "$extension_path"
        elif [ "$install_scope" = "all" ]; then
          ${pkgs.nodejs_22}/bin/npm ci --ignore-scripts --no-audit --no-fund --prefix "$extension_path"
        else
          printf 'Unsupported Pi extension dependency scope: %s\n' "$install_scope" >&2
          false
        fi
        if [ "$post_install" = "effect-tsgo" ]; then
          ${pkgs.nodejs_22}/bin/npm run --prefix "$extension_path" prepare
        elif [ -n "$post_install" ]; then
          printf 'Unsupported Pi extension post-install step: %s\n' "$post_install" >&2
          false
        fi
        printf '%s\n' "$stamp_value" > "$stamp_path"
      fi
    }

    browser_path="${config.home.homeDirectory}/.pi/agent/extensions/browser"
    install_pi_extension_dependencies "$browser_path"

    file_search_path="${config.home.homeDirectory}/.pi/agent/extensions/file-search"
    file_search_source="${dotfiles}/home/.pi/agent/extensions/file-search"
    install_pi_extension_dependencies "$file_search_path" production
    if [ -L "$file_search_source/node_modules" ]; then
      if [ "$(/usr/bin/readlink "$file_search_source/node_modules")" != "$file_search_path/node_modules" ]; then
        printf 'Unexpected file-search source node_modules link: %s\n' "$file_search_source/node_modules" >&2
        false
      fi
    elif [ -e "$file_search_source/node_modules" ]; then
      printf 'Refusing to replace existing file-search source node_modules: %s\n' "$file_search_source/node_modules" >&2
      false
    else
      /bin/ln -s -- "$file_search_path/node_modules" "$file_search_source/node_modules"
    fi

    install_pi_extension_dependencies "${config.home.homeDirectory}/.pi/agent/extensions/web-fetch"
    for extension in git-info model-info ui-customization; do
      extension_path="${config.home.homeDirectory}/.pi/agent/extensions/$extension"
      install_pi_extension_dependencies "$extension_path" all effect-tsgo
    done
    PLAYWRIGHT_BROWSERS_PATH="${config.home.homeDirectory}/.pi/agent/extensions/browser/.browsers" \
      ${pkgs.nodejs_22}/bin/node "$browser_path/node_modules/playwright-core/cli.js" install chromium
  '';

  home.activation.migrateLegacyHammerspoonConfig = config.lib.dag.entryBefore [ "checkFilesChanged" "checkLinkTargets" ] ''
    config_path="${config.home.homeDirectory}/.hammerspoon/init.lua"
    config_source="${dotfiles}/home/.hammerspoon/init.lua"
    if [ -f "$config_path" ] && [ ! -L "$config_path" ] && /usr/bin/cmp -s "$config_path" "$config_source"; then
      /bin/rm -- "$config_path"
    fi

    herdr_app_keys_path="${config.home.homeDirectory}/.config/herdr-app/keys.json"
    herdr_app_keys_source="${dotfiles}/home/.config/herdr-app/keys.json"
    if [ -f "$herdr_app_keys_path" ] && [ ! -L "$herdr_app_keys_path" ] && /usr/bin/cmp -s "$herdr_app_keys_path" "$herdr_app_keys_source"; then
      /bin/rm -- "$herdr_app_keys_path"
    fi

    herdr_app_layout_path="${config.home.homeDirectory}/.config/herdr-app/layouts/personal.json"
    herdr_app_layout_source="${dotfiles}/home/.config/herdr-app/layouts/personal.json"
    if [ -f "$herdr_app_layout_path" ] && [ ! -L "$herdr_app_layout_path" ] && /usr/bin/cmp -s "$herdr_app_layout_path" "$herdr_app_layout_source"; then
      /bin/rm -- "$herdr_app_layout_path"
    fi
  '';

  home.file.".local/bin/pi".source = piUpstream + "/bin/pi";
  home.file.".local/bin/omp".source = ohMyPi + "/bin/omp";
  home.file.".local/bin/omp-agy-wrapper".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.local/bin/omp-agy-wrapper";
  # OMP preserves writable config symlinks, including its runtime settings edits.
  home.file.".omp/agent/config.yml".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.omp/agent/config.yml";
  home.file.".omp/agent/AGENTS.md".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/AGENTS.md";
  home.file.".omp/agent/agents/browser_debugger.md".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.omp/agent/agents/browser_debugger.md";
  home.file.".omp/agent/agents/verifier.md".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.omp/agent/agents/verifier.md";
  home.file.".local/bin/owc-container-ready".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.local/bin/owc-container-ready";
  home.file.".local/bin/docker".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.local/bin/docker";
  home.file.".local/bin/docker-compose".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.local/bin/docker-compose";
  home.file.".local/bin/docker-start".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.local/bin/docker-start";
  home.file.".local/bin/docker-stop".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.local/bin/docker-stop";
  home.file.".local/bin/orb".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.local/bin/orb";
  home.file.".local/bin/orbctl".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.local/bin/orbctl";

  home.file.".pi/agent/settings.json".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/settings.json";
  home.file.".pi/agent/claude-rules.json".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/claude-rules.json";
  home.file.".pi/agent/packages/pi-claude-rules".source = piRules;
  home.file.".pi/agent/tsconfig.json".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/tsconfig.json";
  home.file.".pi/agent/agents/Explore.md".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/agents/Explore.md";
  home.file.".pi/agent/agents/researcher.md".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/agents/researcher.md";
  home.file.".pi/agent/keybindings.json".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/keybindings.json";
  home.file.".pi/agent/models.json".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/models.json";
  home.file.".pi/agent/mcp.json".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/mcp.json";
  home.file.".pi/agent/skills/web-debug" = {
    source = config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.agents/skills/web-debug";
    force = true;
  };
  home.file.".pi/agent/themes/catppuccin-latte.json".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/themes/catppuccin-latte.json";
  home.file.".pi/agent/themes/catppuccin-mocha.json".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/themes/catppuccin-mocha.json";
  home.file.".pi/agent/extensions/shared/tool-call-timeout.ts".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/extensions/shared/tool-call-timeout.ts";
  home.file.".pi/agent/extensions/shared/dashboard-state.ts".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/extensions/shared/dashboard-state.ts";
  home.file.".pi/agent/extensions/shared/package.json".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/extensions/shared/package.json";
  home.file.".pi/agent/extensions/git-info".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/extensions/git-info";
  home.file.".pi/agent/extensions/model-info".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/extensions/model-info";
  home.file.".pi/agent/extensions/ui-customization".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/extensions/ui-customization";
  home.file.".pi/agent/themes/prime.json".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/themes/prime.json";
  home.file.".pi/agent/themes/github-dark-default.json".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/themes/github-dark-default.json";
  home.file.".pi/agent/extensions/fullscreen-navigation.ts".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/extensions/fullscreen-navigation.ts";
  home.file.".pi/agent/extensions/mcp-shortcut.ts".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/extensions/mcp-shortcut.ts";
  home.file.".pi/agent/extensions/prompt-snippets".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/extensions/prompt-snippets";
  home.file.".pi/agent/extensions/herdr-pane-name".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/extensions/herdr-pane-name";
  home.file.".pi/agent/extensions/terminal-status-title.js".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/extensions/terminal-status-title.js";
  home.file.".pi/agent/extensions/mac-system-theme.ts".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/extensions/mac-system-theme.ts";
  home.file.".pi/agent/extensions/supabase-keychain".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/extensions/supabase-keychain";
  home.file.".pi/agent/extensions/lib/herdr-blocked.ts".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/extensions/lib/herdr-blocked.ts";
  home.file.".pi/agent/extensions/lib/credential-safety.ts".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/extensions/lib/credential-safety.ts";
  home.file.".pi/agent/extensions/lib/terminal-safety.ts".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/extensions/lib/terminal-safety.ts";
  home.file.".pi/agent/extensions/browser/.gitignore".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/extensions/browser/.gitignore";
  home.file.".pi/agent/extensions/browser/README.md".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/extensions/browser/README.md";
  home.file.".pi/agent/extensions/browser/index.ts".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/extensions/browser/index.ts";
  home.file.".pi/agent/extensions/browser/network-serialization.ts".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/extensions/browser/network-serialization.ts";
  home.file.".pi/agent/extensions/browser/package.json".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/extensions/browser/package.json";
  home.file.".pi/agent/extensions/browser/package-lock.json".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/extensions/browser/package-lock.json";
  home.file.".pi/agent/extensions/file-search/.gitignore".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/extensions/file-search/.gitignore";
  home.file.".pi/agent/extensions/file-search/index.spec.ts".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/extensions/file-search/index.spec.ts";
  home.file.".pi/agent/extensions/file-search/index.ts".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/extensions/file-search/index.ts";
  home.file.".pi/agent/extensions/file-search/package-lock.json".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/extensions/file-search/package-lock.json";
  home.file.".pi/agent/extensions/file-search/package.json".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/extensions/file-search/package.json";
  home.file.".pi/agent/extensions/file-search/src/args.ts".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/extensions/file-search/src/args.ts";
  home.file.".pi/agent/extensions/file-search/src/binaries.ts".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/extensions/file-search/src/binaries.ts";
  home.file.".pi/agent/extensions/file-search/src/output.ts".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/extensions/file-search/src/output.ts";
  home.file.".pi/agent/extensions/file-search/src/process.ts".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/extensions/file-search/src/process.ts";
  home.file.".pi/agent/extensions/file-search/src/prompt.ts".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/extensions/file-search/src/prompt.ts";
  home.file.".pi/agent/extensions/file-search/tsconfig.json".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/extensions/file-search/tsconfig.json";
  home.file.".pi/agent/extensions/web-fetch/.gitignore".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/extensions/web-fetch/.gitignore";
  home.file.".pi/agent/extensions/web-fetch/index.ts".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/extensions/web-fetch/index.ts";
  home.file.".pi/agent/extensions/web-fetch/jina-fallback.ts".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/extensions/web-fetch/jina-fallback.ts";
  home.file.".pi/agent/extensions/web-fetch/response-body.ts".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/extensions/web-fetch/response-body.ts";
  home.file.".pi/agent/extensions/web-fetch/package.json".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/extensions/web-fetch/package.json";
  home.file.".pi/agent/extensions/web-fetch/package-lock.json".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/extensions/web-fetch/package-lock.json";
  home.file.".pi/agent/extensions/copy-all/index.ts".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/extensions/copy-all/index.ts";
  home.file.".pi/agent/extensions/up-to-date.ts".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.pi/agent/extensions/up-to-date.ts";
  # The font and its ligature map share one pinned Nix owner/version.
  home.file."Library/Fonts/sketchybar-app-font.ttf".source =
    "${pkgs.sketchybar-app-font}/share/fonts/truetype/sketchybar-app-font.ttf";
  home.file.".local/share/sketchybar/icon_map.lua".source =
    "${pkgs.sketchybar-app-font}/lib/sketchybar-app-font/icon_map.lua";
  home.file.".config/sketchybar".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.config/sketchybar";
  home.file.".aerospace.toml".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.aerospace.toml";
  home.file.".hammerspoon/init.lua".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.hammerspoon/init.lua";
  home.file.".orca/keybindings.json".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.orca/keybindings.json";
  home.file.".config/gh/config.yml".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.config/gh/config.yml";
  home.file."Library/Application Support/lazygit/config.yml".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.config/lazygit/config.yml";
  home.file.".config/wezterm".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.config/wezterm";
  home.file."Library/Application Support/com.mitchellh.ghostty/config.ghostty".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.config/ghostty/config.ghostty";
  home.file.".config/nvim".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.config/nvim";
  home.file.".config/herdr".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.config/herdr";
  home.file.".config/herdr-app/keys.json".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.config/herdr-app/keys.json";
  home.file.".config/herdr-app/layouts/personal.json".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.config/herdr-app/layouts/personal.json";
  home.file.".config/herdr-app/mods/smart-scroll/mod.json".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.config/herdr-app/mods/smart-scroll/mod.json";
  home.file.".config/herdr-app/mods/smart-scroll/main.js".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.config/herdr-app/mods/smart-scroll/main.js";
  home.file.".config/herdr-app/mods/better-alerts" = {
    source = config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.config/herdr-app/mods/better-alerts";
    force = true;
  };
  home.file.".config/herdr-app/mods/cockpit-browser" = {
    source = config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.config/herdr-app/mods/cockpit-browser";
    force = true;
  };
  home.file.".config/herdr-app/mods/file-icons" = {
    source = config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.config/herdr-app/mods/file-icons";
    force = true;
  };
  home.file.".config/herdr-app/mods/file-explorer" = {
    source = config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.config/herdr-app/mods/file-explorer";
    force = true;
  };
  home.file.".config/herdr-app/mods/spaces-sidebar" = {
    source = config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.config/herdr-app/mods/spaces-sidebar";
    force = true;
  };
  home.file.".config/herdr-app/mods/better-sidebar" = {
    source = config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.config/herdr-app/mods/better-sidebar";
    force = true;
  };
  home.file.".config/herdr-app/mods/better-tabs" = {
    source = config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.config/herdr-app/mods/better-tabs";
    force = true;
  };
  home.file.".config/herdr-app/mods/skillsgate" = {
    source = config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.config/herdr-app/mods/skillsgate";
    force = true;
  };
  home.file.".config/herdr-app/mods/skillshare" = {
    source = config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.config/herdr-app/mods/skillshare";
    force = true;
  };
  home.file.".config/herdr-app/mods/file-editor" = {
    source = config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.config/herdr-app/mods/file-editor";
    force = true;
  };
  home.file.".config/herdr-app/mods/editor-links" = {
    source = config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.config/herdr-app/mods/editor-links";
    force = true;
  };
  home.file.".config/herdr-app/mods/remote-localhost" = {
    source = config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.config/herdr-app/mods/remote-localhost";
    force = true;
  };
  home.file.".config/herdr-app/mods/agent-usage" = {
    source = config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.config/herdr-app/mods/agent-usage";
    force = true;
  };
  home.file.".config/herdr-app/mods/sheet-tabs-clean" = {
    source = config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.config/herdr-app/mods/sheet-tabs-clean";
    force = true;
  };
  home.file.".config/herdr-app/mods/space-status" = {
    source = config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.config/herdr-app/mods/space-status";
    force = true;
  };
  home.file.".config/herdr-app/mods/branch-pr" = {
    source = config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.config/herdr-app/mods/branch-pr";
    force = true;
  };
  home.file.".config/herdr-app/mods/project-search" = {
    source = config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.config/herdr-app/mods/project-search";
    force = true;
  };
  home.file.".config/hunk/config.toml".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.config/hunk/config.toml";
  home.file.".config/skillshare/config.yaml".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.config/skillshare/config.yaml";
  home.activation.syncSkillshare = config.lib.dag.entryAfter [ "linkGeneration" ] ''
    if [ -x /opt/homebrew/bin/skillshare ]; then
      run /opt/homebrew/bin/skillshare sync --global --no-tui
    fi
  '';
  home.file."AGENTS.md".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/AGENTS.md";
  home.file.".agents/AGENTS.md".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/AGENTS.md";
  # The preflight and cutover hooks validate and preserve this directory before
  # Home Manager replaces its out-of-store root link, so force is safe here.
  home.file.".agents/skills" = {
    source = config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.agents/skills";
    force = true;
  };
  home.file.".pi/agent/skills/one-bin".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.agents/skills/one-bin";
  home.file.".pi/agent/skills/no-mistakes".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.agents/skills/no-mistakes";
  home.file.".pi/agent/skills/rex-review".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.agents/skills/rex-review";
  home.file.".local/bin/chrome-devtools-axi".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.local/bin/chrome-devtools-axi";
  home.file.".local/bin/one-bin".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.agents/skills/one-bin/scripts/one-bin.mjs";
  home.file.".claude/settings.json".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.claude/settings.json";
  home.file.".claude/statusline.sh".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.claude/statusline.sh";
  home.file.".gemini/antigravity-cli/statusline.sh".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.gemini/antigravity-cli/statusline.sh";
  home.file.".gemini/config/AGENTS.md" = {
    source = config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/AGENTS.md";
    force = true;
  };
  # Antigravity CLI atomically rewrites settings.json (0600) and stores runtime state
  # (trustedWorkspaces, model, permissions) there, so merge defaults instead of symlinking.
  home.activation.configureAntigravitySettings = config.lib.dag.entryAfter [ "linkGeneration" ] ''
    run ${pkgs.python3}/bin/python3 ${./scripts/configure-antigravity-settings.py} \
      --destination "${config.home.homeDirectory}/.gemini/antigravity-cli/settings.json" \
      --color-scheme "adaptive" \
      --trust-workspace "${config.home.homeDirectory}" \
      --trust-workspace "/Volumes/OWC Envoy Ultra"
  '';
  home.file.".claude/CLAUDE.md".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/AGENTS.md";
  home.file.".claude/skills/rex-review".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.agents/skills/rex-review";
  home.file.".codex/AGENTS.md".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/.codex/AGENTS.md";
  # Codex discovers symlinked roles but refuses them at spawn time.
  home.activation.installCodexAgents = config.lib.dag.entryAfter [ "linkGeneration" ] ''
    run ${pkgs.python3}/bin/python3 ${./scripts/install-codex-agents.py} \
      --source "${dotfiles}/home/.codex/agents" \
      --destination "${config.home.homeDirectory}/.codex/agents"
  '';
  # Codex scans ~/.codex/skills; bridge Pi-only roots here without copying skills.
  home.file.".codex/skills/pi-user".source =
    config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/.pi/agent/skills";
  home.file.".codex/skills/pi-mcp-adapter".source =
    config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/.pi/agent/npm/node_modules/pi-mcp-adapter/skills";
  home.file.".codex/skills/pi-plannotator".source =
    config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/.pi/agent/npm/node_modules/@plannotator/pi-extension/skills";
  home.file."OPINIONS.md".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/OPINIONS.md";
}
