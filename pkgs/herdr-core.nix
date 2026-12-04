{
  lib,
  fetchurl,
  stdenv,
}:

# herdr-core (https://herdr.dev): the small server that actually runs
# Herdr's terminals and coding agents, so they keep going when the window
# closes. Ships as a static binary, so packaging is fetch + install.
#
# The app discovers it on PATH or ~/.nix-profile/bin and sees it lives in
# /nix/store/, so it reports the install as nix-managed and never tries to
# update it. To update Herdr, bump the versions+hashes here and rebuild.
stdenv.mkDerivation rec {
  pname = "herdr-core";
  version = "0.1.22";

  src = fetchurl {
    url = "https://releases.herdr.dev/core/${version}/herdr-core-linux-x86_64.tar.gz";
    sha256 = "sha256-MFTsOZLOgMVxXXIcqp3O+mBWch0V3BE/R1CvznY7pd8=";
  };

  # The tarball is flat (herdr-core, LICENSE, THIRD-PARTY-NOTICES at root).
  sourceRoot = ".";

  installPhase = ''
    runHook preInstall

    install -Dm755 herdr-core "$out/bin/herdr-core"
    ln -s herdr-core "$out/bin/hc"
    install -Dm644 LICENSE "$out/share/licenses/herdr-core/LICENSE"
    install -Dm644 THIRD-PARTY-NOTICES "$out/share/licenses/herdr-core/THIRD-PARTY-NOTICES"

    runHook postInstall
  '';

  meta = {
    description = "Herdr core: server that runs terminals and coding agents outside the app";
    homepage = "https://herdr.dev";
    license = lib.licenses.asl20;
    mainProgram = "herdr-core";
    platforms = [ "x86_64-linux" ];
    sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
  };
}
