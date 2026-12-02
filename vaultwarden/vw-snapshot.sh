#!/bin/sh
# Runs inside the Vaultwarden LXC container. Makes /root/vw-backup.tar.gz: a consistent copy of the
# database plus the key and settings files. The Proxmox host calls it nightly and moves the file to the NAS.
set -eu
DATA=/opt/vaultwarden/data
SNAP=/root/vw-snap
rm -rf "$SNAP" /root/vw-backup.tar.gz
mkdir -p "$SNAP"
# SQLite's own backup API, so the copy is consistent even while the server is running.
python3 - "$DATA/db.sqlite3" "$SNAP/db.sqlite3" <<PY
import sqlite3, sys
src = sqlite3.connect(sys.argv[1]); dst = sqlite3.connect(sys.argv[2])
src.backup(dst)
assert dst.execute("pragma integrity_check").fetchone()[0] == "ok", "backup failed integrity check"
dst.close()
PY
cd "$DATA"
for f in config.json rsa_key.pem rsa_key.pub.pem attachments sends; do
  [ -e "$f" ] && cp -a "$f" "$SNAP/"
done
cp -a /opt/vaultwarden/.env "$SNAP/env"
umask 077
tar czf /root/vw-backup.tar.gz -C /root vw-snap
rm -rf "$SNAP"
