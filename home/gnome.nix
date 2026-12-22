{ config, pkgs, lib, ... }:

let
  # Dash to Dock has no "gap from screen edge" setting; lift the bottom dock off the edge.
  # Also swap the "show apps" grid icon for the NixOS snowflake (Ubuntu-style logo button).
  dashToDockPadded = pkgs.gnomeExtensions.dash-to-dock.overrideAttrs (old: {
    postInstall = (old.postInstall or "") + ''
      substituteInPlace $out/share/gnome-shell/extensions/dash-to-dock@micxgx.gmail.com/appIcons.js \
        --replace-fail 'this._iconActor.iconName = `view-app-grid-''${Main.sessionMode.currentMode}-symbolic`;' \
                       "this._iconActor.iconName = 'nix-snowflake-white';"
      echo '#dashtodockContainer.bottom #dash { margin-bottom: 10px; }' \
        >> $out/share/gnome-shell/extensions/dash-to-dock@micxgx.gmail.com/stylesheet.css
    '';
  });

  # Shell CSS rides along in just-perfection: its stylesheet.css becomes a symlink to the live
  # dotfiles/gnome/retro.css, so `gnome-reload-css` re-reads edits with no rebuild or logout.
  # retro.css @imports base.css, baked here: just-perfection's own CSS and panel.css.
  # GNOME caches @imported files for the whole session, so base.css/panel.css changes need a relogin.
  justPerfectionShellCss = pkgs.gnomeExtensions.just-perfection.overrideAttrs (old: {
    postInstall = (old.postInstall or "") + ''
      dir=$out/share/gnome-shell/extensions/just-perfection-desktop@just-perfection
      cat $dir/stylesheet.css ${../dotfiles/gnome/panel.css} > $dir/base.css
      ln -sf /etc/nixos/dotfiles/gnome/retro.css $dir/stylesheet.css
    '';
  });

  gruvboxTheme = {
    name = "Gruvbox-Dark-Soft";
    package = pkgs.gruvbox-gtk-theme.override { colorVariants = [ "dark" ]; tweakVariants = [ "soft" ]; };
  };
in
{
  home.packages = with pkgs; [
    (writeShellScriptBin "gnome-save" ''
      ${dconf}/bin/dconf dump /org/gnome/shell/extensions/ > /etc/nixos/dotfiles/gnome/extensions.ini
      ${dconf}/bin/dconf read /org/gnome/shell/favorite-apps > /etc/nixos/dotfiles/gnome/favorite-apps
      ${git}/bin/git -C /etc/nixos add dotfiles/gnome/extensions.ini dotfiles/gnome/favorite-apps
      echo "Saved GNOME extension settings and dock pins to /etc/nixos/dotfiles/gnome/"
    '')
    # alisferi as a second monitor: its sunshine-second user unit (~/.config/systemd/user on alisferi)
    # turns on the virtual DP-1 right of its main screen and streams only that; stopping it turns DP-1 off
    (writeShellScriptBin "alisferi-second-screen" ''
      ${openssh}/bin/ssh alisferi systemctl --user start sunshine-second || exit 1
      trap '${openssh}/bin/ssh alisferi systemctl --user stop sunshine-second' EXIT
      for _ in $(seq 30); do
        ${curl}/bin/curl -sf -m 1 http://100.64.0.17:37989/serverinfo > /dev/null && break
        sleep 0.5
      done
      # by uuid: Moonlight also has a stale unpaired "alisferi-second" entry
      moonlight stream A919D22E-DACA-8522-690D-B5BEA5EA9F1D "Second Screen"
    '')
    # re-read the shell CSS (retro.css, panel.css) by toggling the extension that loads it
    (writeShellScriptBin "gnome-reload-css" ''
      gnome-extensions disable just-perfection-desktop@just-perfection
      gnome-extensions enable just-perfection-desktop@just-perfection
    '')
    gruvbox-plus-icons
  ];

  home.file.".config/walls".source = config.lib.file.mkOutOfStoreSymlink "/home/saponela/Pictures/wall";

  xdg.desktopEntries.spotify = {
    name = "Spotify";
    genericName = "Music Player";
    exec = "spotify %U";
    icon = "/home/saponela/.local/share/icons/custom_spotify.png";
    categories = [ "Audio" "Music" "Player" "AudioVideo" ];
  };

  xdg.desktopEntries.alisferi-second-screen = {
    name = "alisferi Second Screen";
    exec = "alisferi-second-screen";
    icon = "moonlight";
    categories = [ "Network" "RemoteAccess" ];
  };

  home.pointerCursor = {
    enable = true;
    gtk.enable = true;
    x11.enable = true;
    package = pkgs.phinger-cursors-gruvbox-material;
    name = "phinger-cursors-gruvbox-material";
    size = 24;
  };

  gtk = {
    enable = true;
    # soft variant matches ghostty's gruvbox-material-dark-soft
    theme = gruvboxTheme;
    # libadwaita apps (Nautilus etc.) ignore gtk-theme; this @imports the theme into ~/.config/gtk-4.0/gtk.css
    gtk4.theme = gruvboxTheme;
    iconTheme = {
      name = "Gruvbox-Plus-Dark";
      package = pkgs.gruvbox-plus-icons;
    };
  };

  home.activation.linkWallpapers = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    $DRY_RUN_CMD mkdir -p $HOME/.local/share/backgrounds
    for f in $HOME/Pictures/wall/*; do
      if [ -f "$f" ]; then
        $DRY_RUN_CMD ln -sfn "$f" "$HOME/.local/share/backgrounds/$(basename "$f")"
      fi
    done
  '';

  # Installs and enables GNOME extensions
  programs.gnome-shell = {
    enable = true;
    extensions = map (p: { package = p; }) (with pkgs.gnomeExtensions; [
      status-tray # app tray icons (Telegram, Steam, Discord...) folded into one button; replaces appindicator
      blur-my-shell
      clipboard-indicator
      caffeine
      compiz-alike-magic-lamp-effect
      desktop-icons-ng-ding
      wack-sonoma-lockscreen
      home-assistant-extension
    ]) ++ [ { package = dashToDockPadded; } { package = justPerfectionShellCss; } ];
  };

  # Extension *settings* and dock pins (favorite-apps) are owned by the GUI, not dconf.settings, so they never get reset.
  # Run `gnome-save` to snapshot them into the repo; a fresh machine restores that snapshot once.
  home.activation.restoreGnomeExtensionSettings = lib.hm.dag.entryAfter [ "dconfSettings" ] ''
    if [ -z "$(${pkgs.dconf}/bin/dconf list /org/gnome/shell/extensions/)" ]; then
      $DRY_RUN_CMD ${pkgs.dbus}/bin/dbus-run-session --dbus-daemon=${pkgs.dbus}/bin/dbus-daemon \
        ${pkgs.dconf}/bin/dconf load /org/gnome/shell/extensions/ < ${../dotfiles/gnome/extensions.ini}
    fi
    if [ -z "$(${pkgs.dconf}/bin/dconf read /org/gnome/shell/favorite-apps)" ]; then
      $DRY_RUN_CMD ${pkgs.dbus}/bin/dbus-run-session --dbus-daemon=${pkgs.dbus}/bin/dbus-daemon \
        ${pkgs.dconf}/bin/dconf write /org/gnome/shell/favorite-apps "$(cat ${../dotfiles/gnome/favorite-apps})"
    fi
  '';

  dconf.settings = {
    "org/gnome/desktop/interface" = {
      enable-animations = true;
      color-scheme = "prefer-dark";
      gtk-theme = "Gruvbox-Dark-Soft";
      cursor-theme = "phinger-cursors-gruvbox-material";
      cursor-size = 24;
      icon-theme = "Gruvbox-Plus-Dark";
      # same font as ghostty; Propo = proportional-spaced nerd glyphs, reads better in menus
      font-name = "IosevkaTerm Nerd Font Propo 11";
      document-font-name = "IosevkaTerm Nerd Font Propo 11";
      monospace-font-name = "JetBrainsMono Nerd Font 10";
      enable-hot-corners = false;
      clock-show-weekday = true;
      show-battery-percentage = true;
    };

    "org/gnome/desktop/wm/preferences" = {
      button-layout = "appmenu:minimize,maximize,close";
      action-middle-click-titlebar = "minimize";
      focus-mode = "click";
      resize-with-right-button = true;
    };

    "org/gnome/desktop/wm/keybindings" = {
      close = [ "<Super>q" "<Alt>F4" ];
      switch-windows = [ "<Alt>Tab" ];
      switch-windows-backward = [ "<Shift><Alt>Tab" ];
      switch-applications = [ "<Super>Tab" ];
      switch-applications-backward = [ "<Shift><Super>Tab" ];
      switch-input-source = [ "<Super>space" "XF86Keyboard" ];
      switch-input-source-backward = [ "<Shift><Super>space" "<Shift>XF86Keyboard" ];
      toggle-fullscreen = [ "<Super>f" "F11" ];

      switch-to-workspace-1 = [ "<Super>1" ];
      switch-to-workspace-2 = [ "<Super>2" ];
      switch-to-workspace-3 = [ "<Super>3" ];
      switch-to-workspace-4 = [ "<Super>4" ];
      switch-to-workspace-5 = [ "<Super>5" ];
      switch-to-workspace-6 = [ "<Super>6" ];
      switch-to-workspace-7 = [ "<Super>7" ];
      switch-to-workspace-8 = [ "<Super>8" ];
      switch-to-workspace-9 = [ "<Super>9" ];
      switch-to-workspace-10 = [ "<Super>0" ];

      move-to-workspace-1 = [ "<Super><Shift>1" ];
      move-to-workspace-2 = [ "<Super><Shift>2" ];
      move-to-workspace-3 = [ "<Super><Shift>3" ];
      move-to-workspace-4 = [ "<Super><Shift>4" ];
      move-to-workspace-5 = [ "<Super><Shift>5" ];
      move-to-workspace-6 = [ "<Super><Shift>6" ];
      move-to-workspace-7 = [ "<Super><Shift>7" ];
      move-to-workspace-8 = [ "<Super><Shift>8" ];
      move-to-workspace-9 = [ "<Super><Shift>9" ];
      move-to-workspace-10 = [ "<Super><Shift>0" ];
    };

    "org/gnome/shell/keybindings" = {
      switch-to-application-1 = [];
      switch-to-application-2 = [];
      switch-to-application-3 = [];
      switch-to-application-4 = [];
      switch-to-application-5 = [];
      switch-to-application-6 = [];
      switch-to-application-7 = [];
      switch-to-application-8 = [];
      switch-to-application-9 = [];
    };

    "org/gnome/shell" = {
      # enabled-extensions is generated by programs.gnome-shell below;
      # clear disabled-extensions so a GUI toggle can't override it
      disabled-extensions = [];
    };

    "org/gnome/settings-daemon/plugins/media-keys" = {
      custom-keybindings = [
        "/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/custom0/"
        "/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/custom1/"
      ];
    };

    "org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/custom0" = {
      name = "Launch Terminal (Ctrl-Alt-T)";
      command = "ghostty";
      binding = "<Control><Alt>t";
    };

    "org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/custom1" = {
      name = "Launch Terminal (Super-Return)";
      command = "ghostty";
      binding = "<Super>Return";
    };

    "org/gnome/desktop/input-sources" = {
      sources = [
        (lib.gvariant.mkTuple [ "xkb" "us" ])
        (lib.gvariant.mkTuple [ "xkb" "ge" ])
      ];
      xkb-options = [ "grp:win_space_toggle" "caps:swapescape" ];
    };

    "org/gnome/nautilus/preferences" = {
      default-folder-viewer = "icon-view";
      search-filter-time-type = "last_modified";
    };

    "org/gtk/gtk4/settings/file-chooser" = {
      sort-directories-first = true;
      show-hidden = false;
    };

    "org/gtk/settings/file-chooser" = {
      sort-directories-first = true;
      show-hidden = false;
    };
  };
}
