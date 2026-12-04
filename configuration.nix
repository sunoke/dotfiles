# Edit this configuration file to define what should be installed on
# your system. Help is available in the configuration.nix(5) man page, on
# https://search.nixos.org/options and in the NixOS manual (`nixos-help`).

{
  config,
  lib,
  pkgs,
  llama-cpp,
  simula,
  ...
}:

{
  imports = [
    # Include the results of the hardware scan.
    ./hardware-configuration.nix
  ];

  nixpkgs.config.allowUnfree = true;

  # openldap test017-syncreplication-refresh is flaky (timing-dependent)
  nixpkgs.overlays = [
    (final: prev: {
      openldap = prev.openldap.overrideAttrs (_: {
        doCheck = false;
      });
    })
    # Only build llama-cpp-rocm for gfx1100 (your GPU), not all architectures.
    # The old xxd.cmake patch is no longer needed: upstream reshuffled the tree
    # and `scripts/xxd.cmake` no longer exists in current llama.cpp.
    (final: prev: {
      llama-cpp-rocm =
        (llama-cpp.packages.x86_64-linux.rocm.override { useWebUi = false; }).overrideAttrs (old: {
          # Upstream's `webui` node build is broken (ggml-org/llama.cpp#32252:
          # the @ggml-org/llama-brand npm package ships without the favicon
          # assets the build requires). We build the server with the UI
          # disabled (-DLLAMA_BUILD_UI=OFF), so replace the webui derivation
          # with a no-op to keep it out of the build plan.
          webui = prev.runCommand "llama-ui-skipped" { } "mkdir -p $out";
          cmakeFlags =
            builtins.filter (
              flag: !(lib.hasPrefix "-DCMAKE_HIP_ARCHITECTURES" flag || lib.hasPrefix "-DLLAMA_BUILD_WEBUI" flag)
            ) old.cmakeFlags
            ++ [ "-DCMAKE_HIP_ARCHITECTURES:STRING=gfx1100" ]
            ++ [ "-DLLAMA_BUILD_UI=OFF" ];
        });
    })
  ];
  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];
  # `sunoke` is trusted so nix will honour the `extra-substituters` /
  # `extra-trusted-public-keys` declared by the Simula flake's nixConfig
  # (simula.cachix.org) and pull prebuilt Simula artifacts instead of
  # rebuilding the 1GB Haskell project from source.  See SETUP_NOTES.md.
  nix.settings.trusted-users = [
    "root"
    "sunoke"
  ];

  # Use the systemd-boot EFI boot loader.
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  # Fix broken built-in microphone on Framework 13 AMD AI 300:
  # BIOS falsely reports the AMD ACP device in ACPI tables, creating a phantom
  # sound card that ALSA UCM routes the mic through — producing only noise.
  # Blacklisting these modules prevents the phantom from registering.
  # See: https://github.com/FrameworkComputer/SoftwareFirmwareIssueTracker/issues/166
  boot.blacklistedKernelModules = [
    "snd_acp70"
    "snd_acp_pci"
  ];

  # Make the GTT actually usable for ROCm/HIP allocations on the Radeon 860M
  # iGPU (Framework 13 AMD AI 300), so large models like huihui-27b-abliterated
  # (~17 GB of weights, single 15.88 GiB tensor buffer) fit entirely on GPU.
  # Two knobs are needed:
  # - amdgpu.gttsize=24576 raises the GTT aperture to 24 GiB (what sysfs and
  #   Ollama's scheduler see);
  # - ttm.pages_limit raises TTM's actual per-allocation page budget, which
  #   defaults to 50% of RAM (~15.3 GiB) and silently made the 15.88 GiB
  #   cudaMalloc fail with "out of memory ... unable to allocate ROCm0 buffer".
  # 5242880 pages x 4 KiB = 20 GiB. pages_limit is a cap, not a reservation,
  # so the rest of RAM stays available to the OS (TTM allocates on demand).
  # See ggml-org/llama.cpp#19818 (AMD's recommended ttm.pages_limit fix) and
  # ollama#13196. Note: on consumer APUs only plain ttm.* works (not amdttm.*).
  # Applies on reboot.
  boot.kernelParams = [
    "amdgpu.gttsize=24576"
    "ttm.pages_limit=5242880"
    "ttm.page_pool_size=5242880"
  ];

  networking.hostName = "kichi"; # Define your hostname.
  # Pick only one of the below networking options.
  # networking.wireless.enable = true;  # Enables wireless support via wpa_supplicant.
  networking.networkmanager.enable = true; # Easiest to use and most distros use this by default.

  hardware.bluetooth = {
    enable = true;
    powerOnBoot = true;
    settings = {
      General = {
        Experimental = true; # Show battery charge of Bluetooth devices
      };
    };
  };

  hardware.firmware = [ pkgs.sof-firmware ];

  # Set your time zone.
  time.timeZone = "Europe/Amsterdam";

  # Configure network proxy if necessary
  # networking.proxy.default = "http://user:password@proxy:port/";
  # networking.proxy.noProxy = "127.0.0.1,localhost,internal.domain";

  # Select internationalisation properties.
  i18n.defaultLocale = "en_US.UTF-8";
  console = {
    font = "Lat2-Terminus16";
    #   keyMap = "us";
    useXkbConfig = true; # use xkb.options in tty.
  };

  # Fonts
  fonts.packages = with pkgs; [
    nerd-fonts.lilex
  ];

  # Ollama with ROCm. The Radeon 860M (gfx1150) is not supported by ROCm, so
  # we spoof it as gfx1100 (the same override already used for llama.cpp).
  # Models: huihui_ai/qwen3-abliterated is the uncensored Qwen3 (abliterated);
  # :8b = 5 GB Q4_K_M, :14b = 9 GB (also fits in the 32 GB unified memory).
  services.ollama = {
    enable = true;
    # Static user: stable owner of /var/lib/ollama so the existing model
    # store can be migrated into it with a deterministic chown.
    user = "ollama";
    package = pkgs.ollama-rocm;
    rocmOverrideGfx = "11.0.0"; # Spoof gfx1150 as gfx1100 for ROCm
    # Ollama 0.30+ ignores integrated GPUs by default (iGPU = unreliable for LLMs)
    environmentVariables = {
      OLLAMA_IGPU_ENABLE = "1"; # Use the Radeon 860M
      OLLAMA_FLASH_ATTENTION = "1"; # Required for KV cache quantization on ROCm
      OLLAMA_KV_CACHE_TYPE = "q8_0"; # Halve context memory without much quality loss
    };
    loadModels = [ "huihui_ai/qwen3-abliterated:8b" ];
  };
  # The module hardcodes DynamicUser=true even with a static `user`; that
  # rotates the daemon's uid on every start and breaks ownership of the
  # migrated model store. Force the static user to be really used.
  systemd.services.ollama.serviceConfig.DynamicUser = lib.mkForce false;

  # Fingerprint reader
  # From: https://wiki.nixos.org/wiki/Fingerprint_scanner
  services.fprintd.enable = true;
  # services.fprintd.tod.enable = true;
  # services.fprintd.tod.driver = pkgs.libfprint-2-tod1-goodix;
  security.pam.services.login.fprintAuth = true;
  security.pam.services.sudo.fprintAuth = true;
  security.polkit.enable = true;

  security.pam.services.swaylock = { };

  # Enable the X11 windowing system.
  # services.xserver.enable = true;
  services.xserver.videoDrivers = [ "amdgpu" ];

  # Configure keymap in X11
  services.xserver.xkb.layout = "us";
  services.xserver.xkb.options = "eurosign:e";

  # Enable CUPS to print documents.
  # services.printing.enable = true;

  # Enable sound.
  # services.pulseaudio.enable = true;
  # OR
  services.pipewire = {
    enable = true;
    pulse.enable = true;
  };

  # Enable touchpad support (enabled default in most desktopManager).
  services.libinput.enable = true;

  services.tailscale.enable = true;

  # Nod's official Linux release is distributed as a Flatpak.
  services.flatpak.enable = true;

  services.desktopManager.plasma6.enable = true;

  # Both the plasma6 and niri modules set displayManager.defaultSession
  # (mkDefault "plasma" vs "niri"), which collides — pin the login default
  # here. Plasma stays selectable on the SDDM session chooser.
  services.displayManager.defaultSession = "niri";

  services.displayManager.sddm = {
    enable = true;
    wayland = {
      enable = true;
    };
  };

  services.keyd = {
    enable = true;
    keyboards = {
      laptop = {
        ids = [ "0001:0001" ]; # AT Translated Set 2 keyboard (internal laptop keyboard)
        settings = {
          main = {
            # CapsLock: tap for Escape, hold for navigation layer
            capslock = "overload(nav, esc)";
          };
          "nav" = {
            # Vim-like navigation: CapsLock+hjkl → arrow keys
            h = "left";
            j = "down";
            k = "up";
            l = "right";
          };
        };
      };
    };
  };

  # Define a user account. Don't forget to set a password with ‘passwd’.
  users.users.sunoke = {
    shell = pkgs.zsh;
    isNormalUser = true;
    extraGroups = [
      "wheel"
      "networkmanager"
      "video"
      "render"
      "dialout"
      "adbusers"
      "input"
      "kvm" # Nod's local assistant runtime uses /dev/kvm
    ]; # Enable ‘sudo’ for the user.
    packages = with pkgs; [
      tree
      obsidian
    ];
  };

  users.groups.libvirtd.members = [ "sunoke" ];

  virtualisation.libvirtd.enable = true;

  virtualisation.spiceUSBRedirection.enable = true;

  programs.firefox.enable = true;
  programs.hyprland = {
    enable = true;
    withUWSM = true;
  };

  programs.zsh = {
    enable = true;
  };

  hardware.graphics.enable32Bit = true;
  hardware.graphics.enable = true; # Before 24.11: hardware.opengl.driSupport
  hardware.graphics.extraPackages = with pkgs; [
    rocmPackages.clr
  ];

  programs.uwsm = {
    enable = true;
    waylandCompositors = {
      hyprland = {
        prettyName = "Hyprland";
        comment = "Hyprland compositor managed by UWSM";
        binPath = "/run/current-system/sw/bin/Hyprland";
      };
    };
  };
  environment.sessionVariables.NIXOS_OZONE_WL = "1";
  environment.sessionVariables.HSA_OVERRIDE_GFX_VERSION = "11.0.0"; # Spoof gfx1105 as gfx1100 for ROCm
  # waybar removed — the bar is now a quickshell shell at
  # ~/.config/quickshell/shell.qml (see home.nix: programs.quickshell),
  # spawned by niri in ~/.config/niri/config.kdl
  programs.appimage = {
    enable = true;
    binfmt = true;
    #     package = pkgs.appimage-run.override {
    #  extraPkgs =
    #    pkgs: with pkgs; [
    #      libglvnd
    #      vulkan-loader
    #      mesa
    #      # Add 32-bit libraries for compatibility
    #      pkgsi686Linux.mesa
    #      pkgsi686Linux.libglvnd
    #    ];
    # };
  };
  programs.steam = {
    enable = true;
    remotePlay.openFirewall = true; # Open ports in the firewall for Steam Remote Play
    dedicatedServer.openFirewall = true; # Open ports in the firewall for Source Dedicated Server
    localNetworkGameTransfers.openFirewall = true; # Open ports in the firewall for Steam Local Network Game Transfers
  };

  programs.niri = {
    enable = true;
  };
  # niri 25.08+ auto-spawns xwayland-satellite (>= 0.7) if present in $PATH:
  # it creates X11 sockets and exports $DISPLAY so X11 apps (Steam, etc.) work.

  # Voxtype replaces hyprwhspr-rs; its user service is configured in home.nix.
  services.hyprwhspr-rs.enable = false;
  # whisper-cpp with ROCm HIPBLAS backend for GPU-accelerated speech-to-text.

  # List packages installed in system profile.
  # You can use https://search.nixos.org/ to find more packages (and options).
  environment.systemPackages = with pkgs; [
    xwayland-satellite # required by niri's built-in Xwayland integration (Steam depends on it)
    simula.packages.x86_64-linux.simula # Simula VR window manager (Rokid Max 2)
    neovim # Do not forget to add an editor to edit configuration.nix! The Nano editor is also installed by default.
    wezterm
    wget
    wofi
    git
    gcc
    nil
    ripgrep
    unzip
    nwg-look
    nushell
    helix
    libfprint
    lutris
    virt-manager
    ungoogled-chromium
    brave
    vifm
    nautilus
    fish
    alacritty
    fuzzel
    swaylock
    mako
    swayidle
    tmux
    swaybg
    fzf
    stow
    bat
    fd
    zoxide
    lua
    luajit
    luarocks
    prettier
    qmk

    lazygit
    tree-sitter
    tree
    sesh
    gum
    atuin
    htop
    yazi

    sox

    android-tools
    # ollama CLI comes from services.ollama (ollama-rocm)
    libnotify

    dotnet-sdk_10
    dotnet-runtime_10

    (python3.withPackages (python-pkgs: [
      python-pkgs.pygobject3
    ]))
    libfprint
    gusb
    gobject-introspection

    pkgs.llama-cpp-rocm
    signal-desktop

    # KDE
    kdePackages.discover # Optional: Install if you use Flatpak or fwupd firmware update sevice
    kdePackages.kcalc # Calculator
    kdePackages.kcharselect # Tool to select and copy special characters from all installed fonts
    kdePackages.kclock # Clock app
    kdePackages.kcolorchooser # A small utility to select a color
    kdePackages.kolourpaint # Easy-to-use paint program
    kdePackages.ksystemlog # KDE SystemLog Application
    kdePackages.sddm-kcm # Configuration module for SDDM
    kdiff3 # Compares and merges 2 or 3 files or directories
    kdePackages.isoimagewriter # Optional: Program to write hybrid ISO files onto USB disks
    kdePackages.partitionmanager # Optional: Manage the disk devices, partitions and file systems on your computer
    # Non-KDE graphical packages
    hardinfo2 # System information and benchmarks for Linux systems
    vlc # Cross-platform media player and streaming server
    wayland-utils # Wayland utilities
    wl-clipboard # Command-line copy/paste utilities for Wayland

    cmakeMinimal

    (pkgs.whisper-cpp.override { rocmSupport = true; })
    hyprwhspr-rs
    wtype
    wiremix
  ];

  # Some programs need SUID wrappers, can be configured further or are
  # started in user sessions.
  # programs.mtr.enable = true;
  # programs.gnupg.agent = {
  #   enable = true;
  #   enableSSHSupport = true;
  # };

  # List services that you want to enable:

  # Enable the OpenSSH daemon.
  services.openssh.enable = true;

  # Open ports in the firewall.
  # networking.firewall.allowedTCPPorts = [ ... ];
  # networking.firewall.allowedUDPPorts = [ ... ];
  # Or disable the firewall altogether.
  # networking.firewall.enable = false;

  # Copy the NixOS configuration file and link it from the resulting system
  # (/run/current-system/configuration.nix). This is useful in case you
  # accidentally delete configuration.nix.
  # system.copySystemConfiguration = true;

  # This option defines the first version of NixOS you have installed on this particular machine,
  # and is used to maintain compatibility with application data (e.g. databases) created on older NixOS versions.
  #
  # Most users should NEVER change this value after the initial install, for any reason,
  # even if you've upgraded your system to a new NixOS release.
  #
  # This value does NOT affect the Nixpkgs version your packages and OS are pulled from,
  # so changing it will NOT upgrade your system - see https://nixos.org/manual/nixos/stable/#sec-upgrading for how
  # to actually do that.
  #
  # This value being lower than the current NixOS release does NOT mean your system is
  # out of date, out of support, or vulnerable.
  #
  # Do NOT change this value unless you have manually inspected all the changes it would make to your configuration,
  # and migrated your data accordingly.
  #
  # For more information, see `man configuration.nix` or https://nixos.org/manual/nixos/stable/options#opt-system.stateVersion .
  system.stateVersion = "25.05"; # Did you read the comment?

  # ─── Simula + Rokid Max 2 (USB 04d2:2002) ──────────────────────────────
  # Simula is a VR window manager that runs on top of Godot + wlroots and
  # uses Monado for OpenXR.  The Rokid Max 2 is supported via the in-tree
  # `d_rokid` driver in monado-xv (Simula's monado fork), which treats it
  # as a Rokid Air / Max class 3DoF HMD at 1920x1200.  3840x1200@90 is
  # not yet supported upstream — see SETUP_NOTES.md.
  #
  # We get the package + its bundled monado from the official
  # `github:SimulaVR/Simula` flake (binary-cached at simula.cachix.org).
  # `services.monado.enable` gives us the `xr-hardware` udev rules for
  # the Rokid's HID interfaces.
  services.monado.enable = true; # installs xr-hardware udev rules
  services.monado.package = pkgs.monado; # reuse the system monado

  # `simula-monado-service` ships as a bash script in current Simula, and
  # NixOS 26.11's ensure-wrapper-integrity check refuses wrappers whose target
  # isn't an ELF. The old cap_sys_nice wrapper was a no-op regardless: the
  # kernel ignores file capabilities on scripts, so dropping it keeps the
  # exact effective behavior the system had before. If reprojection ever
  # jitters, re-add real-time scheduling by wrapping simula's pinned
  # monado-service ELF and patching the Simula launcher to exec it
  # (separate task; needs a rebuild of the simula package).

  # Rokid-specific: the Max 2 enumerates as 04d2:2002 over USB and as a
  # DisplayPort alt-mode sink on `card1-DP-*`.  amdgpu direct mode needs
  # the `non-desktop=1` xrandr property on the Rokid's output connector
  # before it will drive it.  We set it via a udev rule so it Just Works
  # when the glasses are plugged in.
  services.udev.extraRules = ''
    # Rokid Air / Max / Max 2: grant the active local user access to the
    # HID interfaces (IMU + mode-switch channels) via uaccess.
    SUBSYSTEM=="usb", ATTR{idVendor}=="04d2", ATTR{idProduct}=="2002", TAG+="uaccess"
    SUBSYSTEM=="usb", ATTR{idVendor}=="04d2", ATTR{idProduct}=="2001", TAG+="uaccess"
    SUBSYSTEM=="usb", ATTR{idVendor}=="04d2", ATTR{idProduct}=="2006", TAG+="uaccess"

    # Mark the Rokid's DP-alt-mode output as non-desktop (required for
    # amdgpu direct mode to drive an HMD).  ID_PATH heuristic: any DP
    # connector on a USB bus is almost always a USB-C alt-mode sink.
    KERNEL=="card*", SUBSYSTEM=="drm", ENV{ID_PATH}=="*usb*", \
      RUN+="${pkgs.xrandr}/bin/xrandr --setprop $tempnode non-desktop 1"

    # Luckfox Lyra (Rockchip RK3506): allow non-root access for flashing
    # via rkdeveloptool / upgrade_tool (Maskrom/Loader mode VID 2207).
    SUBSYSTEM=="usb", ATTRS{idVendor}=="2207", MODE="0666"
  '';

  # OpenXR runtime hint for plain OpenXR clients (so e.g. `monado-cli`
  # works without exporting XR_RUNTIME_JSON by hand).  We use the
  # system-installed monado's runtime manifest, not the Simula bundle's
  # (the Simula one is internal to `simula-monado-service`).
  environment.etc."xdg/openxr/1/active_runtime.json".source =
    "${pkgs.monado}/share/openxr/1/openxr_monado.json";
  # ─────────────────────────────────────────────────────────────────────────
}
