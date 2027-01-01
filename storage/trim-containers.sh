#!/bin/sh
# Runs on the Proxmox host, every week by trim-containers.timer. Hands the space of deleted files back to the
# thin pool for every running container, because unprivileged containers can't do that themselves.
# It touches no files, and VMs are left out. One line per run goes into the log: how full the pool was before and after.
set -eu
POOL=pve/data                       # the thin pool behind local-lvm
LOG=/var/log/trim-containers.log
used() { lvs --noheadings -o data_percent "$POOL" | tr -d ' '; }
before=$(used); result=ok
for id in $(pct list | awk '$2 == "running" {print $1}'); do
  pct fstrim "$id" || result="container $id failed"
done
[ -s "$LOG" ] || echo "date              before   after    result" > "$LOG"
printf '%s  %s%%   %s%%   %s\n' "$(date '+%F %H:%M')" "$before" "$(used)" "$result" >> "$LOG"
[ "$result" = ok ]
