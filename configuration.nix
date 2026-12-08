{ user, ... }:

{
  # Determinate Nix manages the daemon.
  nix.enable = false;
  nixpkgs.config.allowUnfree = true;
  nixpkgs.hostPlatform = "aarch64-darwin";

  system.primaryUser = user;
  users.users.${user} = { home = "/Users/${user}"; };
  system.stateVersion = 6;

  programs.zsh.enableGlobalCompInit = false;

  system.defaults = {
    NSGlobalDomain = {
      AppleInterfaceStyle = "Dark";
      KeyRepeat = 2;
      InitialKeyRepeat = 15;
      _HIHideMenuBar = true;
      AppleShowAllExtensions = true;
    };
    dock.autohide = true;
    finder.FXPreferredViewStyle = "Nlsv";
    finder.CreateDesktop = false;
    trackpad.Clicking = true;
  };

  nix-homebrew = {
    enable = true;
    autoMigrate = true;
    inherit user;
  };

  homebrew = {
    enable = true;
    onActivation.cleanup = "zap";
    onActivation.autoUpdate = true;
    onActivation.extraFlags = [ "--force" ];
    taps = [
      {
        name = "dimajarkov/dotfiles";
        clone_target = "https://github.com/dimajarkov/dotfiles.git";
        trusted = true;
      }
      "nikitabobko/tap"
    ];
    brews = [
      "autoconf"
      "gh"
      "mosh"
      "rjyo/moshi/moshi-hook"
      "herdr"
      "skillshare"
    ];
    casks = [
      "nikitabobko/tap/aerospace"
      "amethyst"
      "bitwarden"
      "claude-code"
      "ghostty"
      "handy"
      "hammerspoon"
      "herdr-app"
      "iina"
      "tailscale-app"
      "vorssaint"
      "wezterm"
    ];
  };
}
