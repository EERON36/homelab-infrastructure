#!/bin/sh
# Runs on the Proxmox host. The Vaultwarden container makes a consistent copy, this host stores it on the NAS.
# /etc/cron.d/vaultwarden-backup, every night at 03:30. The PATH line is needed: pct is in /usr/sbin, where cron doesn't look by itself.
#   PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
#   30 3 * * * root /usr/local/bin/vaultwarden-backup.sh >> /var/log/vaultwarden-backup.log 2>&1
set -eu
CT=102                       # Vaultwarden container ID
NAS=/mnt/pve/NAS-Storage     # NAS storage as mounted by Proxmox
DEST=$NAS/vaultwarden-backups
KEEP_DAYS=30
mountpoint -q "$NAS" || { echo "$(date -Is) NAS not mounted, skipping"; exit 1; }
mkdir -p "$DEST"; chmod 700 "$DEST"
pct exec $CT -- /usr/local/bin/vw-snapshot.sh
pct pull $CT /root/vw-backup.tar.gz "$DEST/vaultwarden-$(date +%F_%H%M).tar.gz" --perms 600
pct exec $CT -- rm -f /root/vw-backup.tar.gz
find "$DEST" -name 'vaultwarden-*.tar.gz' -mtime +$KEEP_DAYS -delete
echo "$(date -Is) backup ok"
