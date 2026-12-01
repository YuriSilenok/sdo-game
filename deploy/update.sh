#!/usr/bin/env bash
# Runs as sdogame, never as root. No VDS or GitHub credentials are required.
set -euo pipefail
umask 022
base=/var/www/sdo-game
exec 9>/opt/sdo-game/update.lock
flock -n 9 || exit 0
cd /opt/sdo-game/repo.git
git fetch --quiet --depth=1 origin +refs/heads/web-build:refs/heads/web-build
revision=$(git rev-parse refs/heads/web-build)
release="$base/releases/$revision"
if [ "$(readlink "$base/current" || true)" = "$release" ]; then
    exit 0
fi
mkdir -p "$release"
git archive refs/heads/web-build | tar -xf - -C "$release"
test -s "$release/index.html"
test -s "$release/index.wasm"
test -s "$release/index.pck"
python3 - "$release" <<'PY'
import json, pathlib, re, sys
path = pathlib.Path(sys.argv[1])
data = json.loads((path / 'version.json').read_text())
assert re.fullmatch(r'[0-9a-f]{40}', data['commit']), 'Invalid source commit'
PY
ln -sfn "$release" "$base/current.next"
mv -Tf "$base/current.next" "$base/current"
echo "Published build $revision"
