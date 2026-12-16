# Flatwork TV cursor theme (FlatworkTV); the module installs it for the
# session (appearance.cursor). Sources and generator: see README.md.
{ lib, stdenvNoCC, librsvg, xcursorgen }:

stdenvNoCC.mkDerivation {
  pname = "flatwork-tv-cursors";
  version = "1.0.0";

  src = lib.cleanSource ./.;

  nativeBuildInputs = [ librsvg xcursorgen ];

  dontConfigure = true;

  buildPhase = ''
    runHook preBuild
    bash ./build.sh "$PWD/theme"
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    mkdir -p $out/share/icons
    cp -r theme/FlatworkTV $out/share/icons/
    runHook postInstall
  '';

  meta = {
    description = "Round, bold XCursor theme for the Flatwork TV launcher";
    platforms = lib.platforms.linux;
  };
}
