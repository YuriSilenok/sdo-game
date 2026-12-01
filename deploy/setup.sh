#!/usr/bin/env bash
# Initial setup only. Run as root on the intended VDS.
set -euo pipefail
test "$(id -u)" = 0
here=$(cd "$(dirname "$0")" && pwd)
test -r /etc/letsencrypt/live/xn--e1afhclgq.xn--p1ai/fullchain.pem
test -r /etc/letsencrypt/live/xn--e1afhclgq.xn--p1ai/privkey.pem
if ss -ltn | grep -qE ':9999[[:space:]]'; then
    echo 'Port 9999 is already in use; refusing to replace another service.' >&2
    exit 1
fi
if ! id sdogame >/dev/null 2>&1; then
    useradd --system --home-dir /opt/sdo-game --shell /usr/sbin/nologin sdogame
fi
install -d -o sdogame -g sdogame -m 0755 /opt/sdo-game /var/www/sdo-game /var/www/sdo-game/releases
install -o root -g root -m 0755 "$here/update.sh" /opt/sdo-game/update.sh
if [ ! -d /opt/sdo-game/repo.git ]; then
    runuser -u sdogame -- git init --bare /opt/sdo-game/repo.git
    runuser -u sdogame -- git -C /opt/sdo-game/repo.git remote add origin https://github.com/YuriSilenok/sdo-game.git
fi
install -m 0644 "$here/sdo-game-update.service" /etc/systemd/system/sdo-game-update.service
install -m 0644 "$here/sdo-game-update.timer" /etc/systemd/system/sdo-game-update.timer
test ! -e /etc/nginx/sites-available/sdo-game
install -m 0644 "$here/nginx.conf" /etc/nginx/sites-available/sdo-game
ln -s /etc/nginx/sites-available/sdo-game /etc/nginx/sites-enabled/sdo-game
if ! nginx -t; then
    unlink /etc/nginx/sites-enabled/sdo-game
    echo 'Nginx validation failed; new site disabled, existing services unchanged.' >&2
    exit 1
fi
systemctl daemon-reload
systemctl enable --now sdo-game-update.timer
systemctl reload nginx
echo 'SDO game site configured on HTTPS port 9999.'
