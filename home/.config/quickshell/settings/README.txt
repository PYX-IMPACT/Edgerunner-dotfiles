Install:
  mkdir -p ~/.config/quickshell && tar -xzf settings.tar.gz -C ~/.config/quickshell
  qs -c settings            # starts the daemon (put it in hyprland.lua autostart)
  qs -c settings ipc call settings toggle
Needs: pw-play / pw-record (pipewire), brightnessctl, swaybg, iwd
