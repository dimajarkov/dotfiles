{ stdenvNoCC, fetchurl, lib }:

stdenvNoCC.mkDerivation rec {
  pname = "oh-my-pi";
  version = "19.3.0";

  # Official standalone Apple Silicon build, pinned to its immutable build ID.
  # SHA-256 is published by the upstream build service's release API.
  src = fetchurl {
    url = "https://build.stencil.so/d/omp/20261129-003145-828ffec/omp-darwin-arm64";
    hash = "sha256-QnLr+1AZiZnF3ON4n0MdaA175Tyngqvj0I2o4YY2bYM=";
  };

  dontUnpack = true;
  dontBuild = true;
  dontFixup = true;
  installPhase = ''
    runHook preInstall
    install -Dm755 "$src" "$out/bin/omp"
    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    export HOME="$TMPDIR/omp-home"
    mkdir -p "$HOME"
    "$out/bin/omp" --version | grep -Fx 'omp/${version}'
    "$out/bin/omp" --help > /dev/null
    runHook postInstallCheck
  '';

  meta = {
    description = "Oh My Pi coding agent";
    homepage = "https://omp.sh";
    license = lib.licenses.mit;
    platforms = [ "aarch64-darwin" ];
    mainProgram = "omp";
  };
}
