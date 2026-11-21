{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  makeWrapper,
  herdrCore,
  vulkan-loader,
  libGL,
  wayland,
  libxcb,
  libxkbcommon,
}:

# The Herdr desktop app (https://herdr.dev): a native window for terminals
# and coding agents, driven by the herdr-core server (see herdr-core.nix).
# Uses the official linux-x86_64 release binary. libxcb/libxkbcommon are
# linked in and patched; Vulkan, EGL and Wayland are dlopen'd at runtime
# and made available through the wrapper.
#
# The binary is deliberately installed WITHOUT its herdr-app.svg beside it:
# the app treats "binary next to its icon" as an installed release and
# would try to download updates next to itself. Next to a Nix store path
# that can never work, so updates come from this flake instead (the app
# behaves like a source build: no self-updates, it only checks the core).
stdenv.mkDerivation rec {
  pname = "herdr-app";
  version = "0.1.16";

  src = fetchurl {
    url = "https://releases.herdr.dev/app/${version}/herdr-app-linux-x86_64.tar.gz";
    sha256 = "sha256-KC0mMhlrI4IGz+Zr+2HA+vKZyhyRhDvQdlIbvjZXEhY=";
  };

  nativeBuildInputs = [ autoPatchelfHook makeWrapper ];
  buildInputs = [ libxcb libxkbcommon stdenv.cc.cc.lib ];

  installPhase = ''
    runHook preInstall

    install -Dm755 herdr-app "$out/lib/herdr-app/herdr-app"

    install -Dm644 herdr-app.svg \
      "$out/share/icons/hicolor/scalable/apps/herdr-app.svg"
    install -Dm644 -t "$out/share/licenses/herdr-app/" \
      LICENSE THIRD-PARTY-NOTICES

    # Same entry as Herdr's own Linux installer.
    mkdir -p "$out/share/applications"
    cat > "$out/share/applications/herdr-app.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=Herdr
Comment=Terminals and coding agents that keep running
Exec=herdr-app
Icon=herdr-app
Terminal=false
Categories=Development;
StartupWMClass=herdr-app
EOF

    mkdir -p "$out/bin"
    makeWrapper "$out/lib/herdr-app/herdr-app" "$out/bin/herdr-app" \
      --prefix PATH : "${lib.makeBinPath [ herdrCore ]}" \
      --prefix LD_LIBRARY_PATH : "${lib.makeLibraryPath [
        vulkan-loader libGL wayland libxcb libxkbcommon
      ]}" \
      --set-default HERDR_TELEMETRY 0

    runHook postInstall
  '';

  meta = {
    description = "Desktop app for terminals and coding agents that keep running";
    homepage = "https://herdr.dev";
    license = lib.licenses.asl20;
    mainProgram = "herdr-app";
    platforms = [ "x86_64-linux" ];
    sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
  };
}
