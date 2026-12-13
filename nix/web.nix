# Web app runner: a Chromium-based browser in kiosk mode with the TV
# navigation aid (D-pad / controller focus in the launcher's focus look).
# Configured entirely through the app's environment; see web/controller.cjs.
{ lib, runCommand, nodejs, makeWrapper }:

runCommand "home-theatre-web" {
  src = lib.cleanSource ../web;
  nativeBuildInputs = [ nodejs makeWrapper ];
  meta.mainProgram = "home-theatre-web";
} ''
  cp -r $src source
  chmod -R u+w source
  cd source
  for f in controller.cjs core.cjs page.js; do node --check $f; done
  HOME=$TMPDIR node --test *.test.cjs
  install -Dm644 -t $out/lib/home-theatre-web controller.cjs core.cjs page.js
  makeWrapper ${nodejs}/bin/node $out/bin/home-theatre-web \
    --add-flags $out/lib/home-theatre-web/controller.cjs
''
