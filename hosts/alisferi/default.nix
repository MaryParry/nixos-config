{ config, pkgs, inputs, ... }:

let
  # Only the login theme: the rest of whitesur-kde (with the Apple logos swapped
  # out) is installed per-user in home/plasma.nix
  whitesur-sddm = pkgs.runCommand "whitesur-sddm" { } ''
    theme=$out/share/sddm/themes/WhiteSur-dark
    mkdir -p $out/share/sddm/themes
    cp -r ${pkgs.whitesur-kde}/share/sddm/themes/WhiteSur-dark $theme
    chmod -R u+w $theme
    # VirtualKeyboardLoader was dropped from org.kde.breeze.components in
    # Plasma 6.x, and without it the whole theme fails to load. The theme
    # hides its virtual keyboard button anyway, so remove the loader
    sed -i -e '/^        VirtualKeyboardLoader {/,/^        }/d' \
      -e 's/inputPanel\.keyboardActive/false/' \
      -e '/inputPanel\.showHide()/d' $theme/Main.qml
    cp ${../../dotfiles/walls/lock.png} $theme/lock.png
    printf '[General]\ntype=image\nbackground=lock.png\n' > $theme/theme.conf.user
  '';
in
{
  imports = [
    ./hardware-configuration.nix
    ../../modules/amd-gpu.nix
    ./remote-unlock.nix
  ];

  networking.hostName = "alisferi";

  # Wake from shutdown with a magic packet to 0c:9d:92:79:bb:22
  # (also needs Wake on LAN enabled and ErP off in the BIOS)
  networking.interfaces.enp0s31f6.wakeOnLan.enable = true;

  services.desktopManager.plasma6.enable = true;
  services.displayManager.defaultSession = "plasma";

  # Boot straight into Plasma so Sunshine has a session to stream after a WoL
  services.displayManager.autoLogin = {
    enable = true;
    user = "saponela";
  };

  services.displayManager.sddm = {
    enable = true;
    wayland.enable = true;
    theme = "WhiteSur-dark";
    extraPackages = with pkgs.kdePackages; [ qt5compat plasma5support ];
  };

  # Game streaming host; connect from tetri with Moonlight (pair at https://localhost:47990)
  services.sunshine = {
    enable = true;
    autoStart = true;
    capSysAdmin = true; # KMS capture on Wayland
  };

  # Fake monitor on the empty DP-1 so tetri can be a second screen: KWin sees a
  # real output, and Moonlight on tetri streams just that one (pick its Display
  # number in the Sunshine web UI; the log lists "Monitor N is DP-1").
  # Turn it off in Display settings when tetri isn't connected
  hardware.display.edid.modelines."tetri_1080" = "138.50 1920 1968 2000 2080 1080 1083 1088 1111 +hsync -vsync";
  hardware.display.outputs."DP-1" = {
    edid = "tetri_1080.bin";
    mode = "e";
  };

  environment.systemPackages = [
    whitesur-sddm
    inputs.kwin-effects-better-blur-dx.packages.${pkgs.stdenv.hostPlatform.system}.default
  ];

  home-manager.users.saponela.imports = [ ../../home/plasma.nix ];
}
