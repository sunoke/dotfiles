{
  config,
  pkgs,
  kickstart-nixvim,
  nixvim,
  pi,
  tuios,
  voicebox,
  voxtype,
  ...
}:

let
  voiceboxPkgConfigPath = pkgs.lib.makeSearchPath "lib/pkgconfig" [
    pkgs.openssl.dev
    pkgs.zlib.dev
    pkgs.glib.dev
    pkgs.gtk3.dev
    pkgs.gdk-pixbuf.dev
    pkgs.pango.dev
    pkgs.cairo.dev
    pkgs.atk.dev
    pkgs.alsa-lib.dev
    pkgs.harfbuzz.dev
    pkgs.libsoup_3.dev
    pkgs.webkitgtk_4_1.dev
    pkgs.libayatana-appindicator.dev
    pkgs.dbus.dev
  ];

  voiceboxPkgConfigSharePath = pkgs.lib.makeSearchPath "share/pkgconfig" [
    pkgs.openssl.dev
    pkgs.zlib.dev
    pkgs.glib.dev
    pkgs.gtk3.dev
    pkgs.gdk-pixbuf.dev
    pkgs.pango.dev
    pkgs.cairo.dev
    pkgs.atk.dev
    pkgs.alsa-lib.dev
    pkgs.harfbuzz.dev
    pkgs.libsoup_3.dev
    pkgs.webkitgtk_4_1.dev
    pkgs.libayatana-appindicator.dev
    pkgs.dbus.dev
  ];

  voiceboxGstreamerOut = pkgs.lib.getOutput "out" pkgs.gst_all_1.gstreamer;

  voiceboxGstPluginSystemPath = builtins.concatStringsSep ":" [
    "${voiceboxGstreamerOut}/lib/gstreamer-1.0"
    "${pkgs.gst_all_1.gst-plugins-base}/lib/gstreamer-1.0"
    "${pkgs.gst_all_1.gst-plugins-good}/lib/gstreamer-1.0"
    "${pkgs.gst_all_1.gst-plugins-bad}/lib/gstreamer-1.0"
  ];

  voiceboxGstPluginScanner = "${voiceboxGstreamerOut}/libexec/gstreamer-1.0/gst-plugin-scanner";

  voiceboxFhs = pkgs.buildFHSEnv {
    name = "voicebox-fhs";
    targetPkgs = pkgs: with pkgs; [
      bash
      coreutils
      git
      just
      bun
      python312
      rustc
      cargo
      pkg-config
      openssl
      openssl.dev
      zlib
      stdenv.cc.cc.lib
      gtk3
      webkitgtk_4_1
      libsoup_3
      glib-networking
      cairo
      pango
      gdk-pixbuf
      atk
      harfbuzz
      librsvg
      libayatana-appindicator
      alsa-lib
      gst_all_1.gstreamer
      gst_all_1.gst-plugins-base
      gst_all_1.gst-plugins-good
      gst_all_1.gst-plugins-bad
      ffmpeg
      sox
      portaudio
      dbus
      libx11
      libxcursor
      libxi
      libxrandr
      libxext
      libxfixes
      libxcb
      libxtst
      libxkbcommon
    ];
    runScript = "bash";
  };

  voiceboxScript = pkgs.writeShellApplication {
    name = "voicebox";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      set -euo pipefail

      export VOICEBOX_DIR="''${XDG_DATA_HOME:-$HOME/.local/share}/voicebox"

      if [ ! -e "$VOICEBOX_DIR/.pi-nix-source" ]; then
        mkdir -p "$(dirname "$VOICEBOX_DIR")"
        rm -rf "$VOICEBOX_DIR"
        cp -r ${voicebox.outPath} "$VOICEBOX_DIR"
        chmod -R u+w "$VOICEBOX_DIR"
        touch "$VOICEBOX_DIR/.pi-nix-source"
      fi

      python <<'PY'
from pathlib import Path
replacements = {
    Path("$VOICEBOX_DIR/tauri/src-tauri/src/main.rs"): [
        ("    let _ = window.set_ignore_cursor_events(false);\n    let _ = window.show();\n", "    #[cfg(not(target_os = \"linux\"))]\n    let _ = window.set_ignore_cursor_events(false);\n    let _ = window.show();\n"),
        ("                    if let Some(window) = handle_for_hide.get_webview_window(DICTATE_WINDOW_LABEL) {\n                        let _ = window.set_ignore_cursor_events(true);\n                        let _ = window.set_position(PhysicalPosition::new(-10_000, -10_000));\n                        let _ = window.hide();\n                    }\n", "                    if let Some(window) = handle_for_hide.get_webview_window(DICTATE_WINDOW_LABEL) {\n                        #[cfg(not(target_os = \"linux\"))]\n                        let _ = window.set_ignore_cursor_events(true);\n                        let _ = window.set_position(PhysicalPosition::new(-10_000, -10_000));\n                        let _ = window.hide();\n                    }\n"),
    ],
    Path("$VOICEBOX_DIR/tauri/src-tauri/src/hotkey_monitor.rs"): [
        ("                let _ = window.set_ignore_cursor_events(false);\n                // Deliberately no set_focus() — taking key focus would yank\n", "                #[cfg(not(target_os = \"linux\"))]\n                let _ = window.set_ignore_cursor_events(false);\n                // Deliberately no set_focus() — taking key focus would yank\n"),
    ],
}
for path, edits in replacements.items():
    text = path.read_text()
    for old, new in edits:
        text = text.replace(old, new)
    path.write_text(text)
PY

      echo "Starting Voicebox from $VOICEBOX_DIR"
      echo "First run will build from source and can take a few minutes."
      exec ${voiceboxFhs}/bin/voicebox-fhs -lc "export OPENSSL_DIR=${pkgs.openssl.dev}; export OPENSSL_LIB_DIR=${pkgs.openssl.out}/lib; export OPENSSL_INCLUDE_DIR=${pkgs.openssl.dev}/include; export PKG_CONFIG_PATH=${voiceboxPkgConfigPath}:${voiceboxPkgConfigSharePath}''${PKG_CONFIG_PATH:+:\$PKG_CONFIG_PATH}; export GST_PLUGIN_SYSTEM_PATH_1_0=${voiceboxGstPluginSystemPath}; export GST_PLUGIN_PATH_1_0=\$GST_PLUGIN_SYSTEM_PATH_1_0; export GST_PLUGIN_SCANNER=${voiceboxGstPluginScanner}; export GST_PLUGIN_SCANNER_1_0=${voiceboxGstPluginScanner}; cd \"$VOICEBOX_DIR\" && if [ ! -x backend/venv/bin/uvicorn ] || [ ! -x tauri/node_modules/.bin/tauri ]; then just setup; fi && just dev"
    '';
  };

  voiceboxBuildScript = pkgs.writeShellApplication {
    name = "voicebox-build";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      set -euo pipefail

      export VOICEBOX_DIR="''${XDG_DATA_HOME:-$HOME/.local/share}/voicebox"

      if [ ! -e "$VOICEBOX_DIR/.pi-nix-source" ]; then
        mkdir -p "$(dirname "$VOICEBOX_DIR")"
        rm -rf "$VOICEBOX_DIR"
        cp -r ${voicebox.outPath} "$VOICEBOX_DIR"
        chmod -R u+w "$VOICEBOX_DIR"
        touch "$VOICEBOX_DIR/.pi-nix-source"
      fi

      python <<'PY'
from pathlib import Path
replacements = {
    Path("$VOICEBOX_DIR/tauri/src-tauri/src/main.rs"): [
        ("    let _ = window.set_ignore_cursor_events(false);\n    let _ = window.show();\n", "    #[cfg(not(target_os = \"linux\"))]\n    let _ = window.set_ignore_cursor_events(false);\n    let _ = window.show();\n"),
        ("                    if let Some(window) = handle_for_hide.get_webview_window(DICTATE_WINDOW_LABEL) {\n                        let _ = window.set_ignore_cursor_events(true);\n                        let _ = window.set_position(PhysicalPosition::new(-10_000, -10_000));\n                        let _ = window.hide();\n                    }\n", "                    if let Some(window) = handle_for_hide.get_webview_window(DICTATE_WINDOW_LABEL) {\n                        #[cfg(not(target_os = \"linux\"))]\n                        let _ = window.set_ignore_cursor_events(true);\n                        let _ = window.set_position(PhysicalPosition::new(-10_000, -10_000));\n                        let _ = window.hide();\n                    }\n"),
    ],
    Path("$VOICEBOX_DIR/tauri/src-tauri/src/hotkey_monitor.rs"): [
        ("                let _ = window.set_ignore_cursor_events(false);\n                // Deliberately no set_focus() — taking key focus would yank\n", "                #[cfg(not(target_os = \"linux\"))]\n                let _ = window.set_ignore_cursor_events(false);\n                // Deliberately no set_focus() — taking key focus would yank\n"),
    ],
}
for path, edits in replacements.items():
    text = path.read_text()
    for old, new in edits:
        text = text.replace(old, new)
    path.write_text(text)
PY

      echo "Building Voicebox in $VOICEBOX_DIR"
      exec ${voiceboxFhs}/bin/voicebox-fhs -lc "export OPENSSL_DIR=${pkgs.openssl.dev}; export OPENSSL_LIB_DIR=${pkgs.openssl.out}/lib; export OPENSSL_INCLUDE_DIR=${pkgs.openssl.dev}/include; export PKG_CONFIG_PATH=${voiceboxPkgConfigPath}:${voiceboxPkgConfigSharePath}''${PKG_CONFIG_PATH:+:\$PKG_CONFIG_PATH}; export GST_PLUGIN_SYSTEM_PATH_1_0=${voiceboxGstPluginSystemPath}; export GST_PLUGIN_PATH_1_0=\$GST_PLUGIN_SYSTEM_PATH_1_0; export GST_PLUGIN_SCANNER=${voiceboxGstPluginScanner}; export GST_PLUGIN_SCANNER_1_0=${voiceboxGstPluginScanner}; cd \"$VOICEBOX_DIR\" && if [ ! -x backend/venv/bin/uvicorn ] || [ ! -x tauri/node_modules/.bin/tauri ]; then just setup; fi && just build"
    '';
  };
  # Herdr (https://herdr.dev): desktop app for running coding agents, plus
  # herdr-core, the server that keeps its terminals alive after the window
  # closes. Packaged from official release tarballs; to update, bump the
  # versions+hashes in flake/pkgs/. Note: the app wrapper defaults
  # HERDR_TELEMETRY=0 (usage telemetry is on by default upstream).
  herdrCore = pkgs.callPackage ./pkgs/herdr-core.nix { };
  herdrApp = pkgs.callPackage ./pkgs/herdr-app.nix { inherit herdrCore; };
in
{
  imports = [
    kickstart-nixvim.homeModules.default
    voxtype.homeManagerModules.default
  ];

  # Home Manager needs a bit of information about you and the paths it should
  # manage.
  home.username = "sunoke";
  home.homeDirectory = "/home/sunoke";
  # ~/.local/bin holds agent CLIs installed beside their apps; put it on every
  # shell's PATH.
  home.sessionPath = [ "${config.home.homeDirectory}/.local/bin" ];

  # This value determines the Home Manager release that your configuration is
  # compatible with. This helps avoid breakage when a new Home Manager release
  # introduces backwards incompatible changes.
  #
  # You should not change this value, even if you update Home Manager. If you do
  # want to update the value, then make sure to first check the Home Manager
  # release notes.
  home.stateVersion = "25.05"; # Please read the comment before changing.

  # The home.packages option allows you to install Nix packages into your
  # environment.
  home.packages = [
    pkgs.brightnessctl
    pkgs.prusa-slicer
    pkgs.gh
    pkgs.claude-code
    tuios.packages.x86_64-linux.default
    pi.packages.x86_64-linux.default
    voiceboxScript
    voiceboxBuildScript
    herdrCore
    herdrApp
    pkgs.codex
    pkgs.t3code
    pkgs.zed-editor
  ];

  home.sessionVariables.EDITOR = "nvim";

  # Local, offline dictation. The Framework logo key without Fn arrives as
  # KEY_MEDIA (evdev 226), distinct from F12. Voxtype's evdev listener sees
  # both press and release, unlike a niri binding; sunoke is in `input`.
  programs.voxtype = {
    enable = true;
    # v1.3.1's upstream flake omits SQLite even though its binaries link
    # libsqlite3. The local patch also defaults push-to-talk to `code`, which
    # upstream 1.3.1 cannot otherwise do for its built-in evdev hotkey.
    package = voxtype.packages.x86_64-linux.voxtype-vulkan-unwrapped.overrideAttrs (old: {
      buildInputs = (old.buildInputs or [ ]) ++ [ pkgs.sqlite ];
      patches = (old.patches or [ ]) ++ [ ./patches/voxtype-ptt-code-profile.patch ];
    });
    model.name = "large-v3-turbo";
    service.enable = true;
    settings = {
      hotkey = {
        enabled = true;
        key = "MEDIA";
        mode = "push_to_talk";
      };
      audio = {
        max_duration_secs = 180;
        feedback.enabled = true;
      };
      # The Quickshell bar is the only Voxtype indicator.
      osd.enabled = false;
      tray.enabled = false;
      # Do not offer to enable meeting transcription when the daemon starts.
      meeting.offer_enable = false;
      whisper = {
        language = "en";
        threads = 8;
        # Generic fallback. The default `code` profile appends the product
        # vocabulary below for Framework-key push-to-talk and both toggles.
        initial_prompt = "Software development dictation.";
      };
      output = {
        mode = "type";
        fallback_to_clipboard = true;
        pre_type_delay_ms = 100;
        notification.on_transcription = false;
      };
      # Explicit profile used by niri, the bar, and (through the local package
      # patch above) Framework-key push-to-talk. An explicit modifier wins.
      profiles.code.vocabulary.terms = [
        "Quickshell"
        "niri"
        "Herdr"
        "pi"
      ];
      text = {
        spoken_punctuation = true;
        replacements = {
          "vox type" = "Voxtype";
          "nix os" = "NixOS";
          "quick show" = "Quickshell";
          "quick shell" = "Quickshell";
          "neary" = "niri";
          "herder" = "Herdr";
          "p i" = "pi";
        };
      };
    };
  };

  # Let Home Manager install and manage itself.
  programs.home-manager.enable = true;

  programs.zsh = {
    enable = true;
    syntaxHighlighting.enable = true;

    shellAliases = {
      update = "sudo nixos-rebuild switch --flake /home/sunoke/flake#kichi";
    };

    zplug = {
      enable = true;
      plugins = [
        { name = "zsh-users/zsh-syntax-highlighting"; }
        { name = "zsh-users/zsh-completions"; }
        { name = "zsh-users/zsh-autosuggestions"; }
        { name = "Aloxaf/fzf-tab"; }
        {
          name = "romkatv/powerlevel10k";
          tags = [
            "as:theme"
            "depth:1"
          ];
        }
      ];
    };

    initContent = "source ~/.p10k.zsh";
  };

  home.file.".p10k.zsh" = {
    source = ./.p10k.zsh;
    force = true;   # deliberately replaces the pre-Catppuccin prompt
  };
  xdg.configFile."alacritty" = {
    source = ./alacritty;
    recursive = true;
  };
  home.file."Pictures/everforest-glade.jpg" = {
    source = ./wallpapers/everforest-glade.jpg;
    force = true;
  };
  xdg.configFile."niri/config.kdl".source = ./niri/config.kdl;
  xdg.configFile."quickshell/shell.qml".source = ./quickshell/shell.qml;
  xdg.configFile."quickshell/ControlCenter.qml".source = ./quickshell/ControlCenter.qml;
  xdg.configFile."quickshell/Notifications.qml".source = ./quickshell/Notifications.qml;

  # Herdr app (see pkgs/herdr-app.nix): custom terminal themes. herdr-app
  # only reads themes/, so store symlinks are fine. Note settings.json and keys.json are
  # deliberately NOT declared here: the app rewrites both while running
  # (zoom, Settings UI, key edits), so they must stay regular, mutable
  # files in ~/.config/herdr-app.
  xdg.configFile."herdr-app/themes/catppuccin.json" = {
    source = ./herdr-app/themes/catppuccin.json;
    force = true; # adopt the live-written copy on first activation
  };
  xdg.configFile."herdr-app/themes/cyberpunk.json" = {
    source = ./herdr-app/themes/cyberpunk.json;
    force = true;
  };

  home.file.".pi/agent/themes/cyberpunk.json" = {
    source = ./pi/cyberpunk.json;
    force = true;
  };

  home.file.".pi/agent/themes/catppuccin-mocha.json" = {
    source = ./pi/catppuccin-mocha.json;
    force = true;
  };

  home.file.".t3/userdata/themes/everforest-dark-medium.json" = {
    source = ./t3/everforest-dark-medium.json;
    force = true;
  };

  home.file.".t3/userdata/themes/catppuccin-mocha.json" = {
    source = ./t3/catppuccin-mocha.json;
    force = true;
  };

  programs.nixvim = {
    enable = true;
    nixpkgs.source = nixvim.inputs.nixpkgs;
  };

  programs.hyprlock.enable = true;

  programs.quickshell.enable = true;
}
