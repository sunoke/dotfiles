{
  appimageTools,
  fetchurl,
  lib,
  makeDesktopItem,
  makeWrapper,
  stdenv,
  stdenvNoCC,
}:

let
  version = "2.4.5";
  release = "https://github.com/anomalyco/opencode/releases/download/v${version}";
  commonMeta = {
    homepage = "https://opencode.ai";
    license = lib.licenses.mit;
    platforms = [ "x86_64-linux" ];
    sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
  };
  desktopItem = makeDesktopItem {
    name = "ai.opencode";
    desktopName = "OpenCode";
    exec = "opencode-desktop %U";
    icon = "opencode-desktop";
    startupWMClass = "ai.opencode.desktop";
    categories = [ "Development" ];
    mimeTypes = [ "x-scheme-handler/opencode" ];
  };
  desktopImage = {
    pname = "opencode-desktop";
    inherit version;
    src = fetchurl {
      url = "${release}/opencode-desktop-linux-x86_64.AppImage";
      hash = "sha256-3u/ybXUtgETjGc8NtIlpbbTjFUR8fY0vy/cCFHUirzk=";
    };
  };
  desktopContents = appimageTools.extract desktopImage;
in
{
  cli = stdenvNoCC.mkDerivation {
    pname = "opencode";
    inherit version;
    src = fetchurl {
      url = "${release}/opencode-linux-x64.tar.gz";
      hash = "sha256-UaQ55VItTdBcKsjpfPPP3e/9w9QRb2RKy5AXQdlA/f8=";
    };
    nativeBuildInputs = [ makeWrapper ];
    sourceRoot = ".";
    dontBuild = true;
    # Patching the ELF breaks Bun's embedded OpenCode payload.
    dontFixup = true;
    installPhase = ''
      runHook preInstall
      install -Dm755 opencode "$out/libexec/opencode"
      makeWrapper ${stdenv.cc.bintools.dynamicLinker} "$out/bin/opencode" \
        --add-flag "$out/libexec/opencode"
      runHook postInstall
    '';
    meta = commonMeta // {
      description = "OpenCode terminal coding agent";
      mainProgram = "opencode";
    };
  };

  desktop = appimageTools.wrapType2 (desktopImage // {
    extraInstallCommands = ''
      install -Dm644 ${desktopItem}/share/applications/ai.opencode.desktop \
        "$out/share/applications/ai.opencode.desktop"
      install -Dm644 ${desktopContents}/.DirIcon \
        "$out/share/icons/hicolor/128x128/apps/opencode-desktop.png"
    '';
    meta = commonMeta // {
      description = "OpenCode desktop coding agent";
      mainProgram = "opencode-desktop";
    };
  });
}
