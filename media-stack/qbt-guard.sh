#!/bin/sh
# Self-healing for the download client. It shares the VPN container's network, so when the
# VPN container restarts, the client is left with no network until it is recreated.
# Runs from cron every minute:  * * * * * /path/to/media-stack/qbt-guard.sh
cd "$(dirname "$0")" || exit 1
[ "$(docker inspect -f '{{.State.Health.Status}}' gluetun 2>/dev/null)" = healthy ] || exit 0
has_tun() { docker exec qbittorrent test -e /sys/class/net/tun0 2>/dev/null; }
has_tun && exit 0
sleep 20; has_tun && exit 0
echo "$(date -Is) qbittorrent lost the VPN network, recreating" >> qbt-guard.log
docker compose up -d --force-recreate qbittorrent >> qbt-guard.log 2>&1
