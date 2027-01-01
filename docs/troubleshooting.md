# Troubleshooting log

Real problems I've run into while building and running my homelab. I write each one down the same way: what I saw, what caused it, how I fixed it, and what I took from it. Writing it down makes me slow down and find the actual cause instead of just trying things until it works.

## Contents

1. [Docker host could not reach the NAS](#1-docker-host-could-not-reach-the-nas)
2. [New files on the NAS didn't show up in my media apps](#2-new-files-on-the-nas-didnt-show-up-in-my-media-apps)
3. [An app VM nearly ran out of disk space](#3-an-app-vm-nearly-ran-out-of-disk-space)
4. [GitHub stopped running my CI jobs](#4-github-stopped-running-my-ci-jobs)
5. [My web app was down for 9 hours after a nightly restart](#5-my-web-app-was-down-for-9-hours-after-a-nightly-restart)
6. [SSH said "Permission denied" with the right key](#6-ssh-said-permission-denied-with-the-right-key)
7. [VPN port forwarding hook got 403 Forbidden](#7-vpn-port-forwarding-hook-got-403-forbidden)
8. [Metadata lookups timed out](#8-metadata-lookups-timed-out)
9. [Disk failure and a partly lost library](#9-disk-failure-and-a-partly-lost-library)
10. [Library import skipped films that existed](#10-library-import-skipped-films-that-existed)
11. [Download client lost its network after a VPN restart](#11-download-client-lost-its-network-after-a-vpn-restart)
12. [DNS went down because its disk was full](#12-dns-went-down-because-its-disk-was-full)
13. [One indexer always timed out](#13-one-indexer-always-timed-out)
14. [Monitoring agent only listened on localhost](#14-monitoring-agent-only-listened-on-localhost)
15. [Password manager extension said my password was wrong](#15-password-manager-extension-said-my-password-was-wrong)
16. [A fake episode that was really a program](#16-a-fake-episode-that-was-really-a-program)
17. [Everything on the laptop went down at midnight](#17-everything-on-the-laptop-went-down-at-midnight)
18. [The laptop's Wi-Fi kept crashing after the router changed channel](#18-the-laptops-wi-fi-kept-crashing-after-the-router-changed-channel)
19. [My password backup failed for 30 nights without a word](#19-my-password-backup-failed-for-30-nights-without-a-word)
20. [A node was 81% full, but half of it was empty](#20-a-node-was-81-full-but-half-of-it-was-empty)

---

## 1. Docker host could not reach the NAS

**Area:** Networking, firewall · **Tools:** `nft`, `iptables`, `ufw`, NFS

**What I saw.** I moved my media stack to the CI runner laptop. After that, the NFS mount to the NAS just hung. The laptop couldn't ping anything on my home network, not even the router, but internet access and incoming SSH still worked.

**Cause.** My own hardening. The laptop has an nftables table that blocks every outgoing connection to my home network, so CI jobs can't reach anything there. `iptables -S` and `ufw status` showed nothing, because these rules live in their own nftables table. `nft list ruleset` showed them right away.

**Fix.** I kept the isolation and added two narrow exceptions before the block rule: one TCP port to the NAS for NFSv4, and one to Jellyfin. I added them to the script that builds the rules, not to the live rules, because a timer reloads the rules every minute and would have wiped a live change.

**What I learned.** `iptables` and `ufw` don't show every rule, so I check `nft list ruleset` too. If something resets itself, change it where it comes from.

---

## 2. New files on the NAS didn't show up in my media apps

**Area:** Storage, NFS, LXC · **Tools:** NFS, Proxmox LXC

**What I saw.** Audiobookshelf, and I think Jellyfin too, could read what was already on the NAS, but new or updated files didn't show up.

**My setup.** The NAS is connected in two ways. Proxmox mounts it on both nodes as storage for backups, dumps and ISO images. And the media containers mount the share themselves, straight to their media folder.

**Cause.** Two separate things. After a reboot, the container sometimes tried to mount the share before it was ready, so the mount didn't come up properly. And even when the mount works, the apps can miss new files. My understanding is that they watch their folders for changes, and those change notifications don't reliably reach them over NFS when the files are added from another machine.

**Fix.** I added a short delay before the share is mounted when the container starts, and that solved the startup problem. If an app still gets stuck now and then, restarting its service is usually enough.

**What I learned.** A mount that works when you test it can still fail at boot, because things start in a different order. And a share being mounted doesn't mean the app notices new files on it.

**Next step.** Set the apps to scan their libraries on a schedule, so they don't depend on noticing changes by themselves.

---

## 3. An app VM nearly ran out of disk space

**Area:** Storage, Proxmox, Linux · **Tools:** Proxmox, `lsblk`, `cryptsetup`, `resize2fs`, `df`

**What I saw.** An update to a web app I host in a VM stopped before it began. Its pre-update check said the data disk needed at least 20 GiB free, and it only had 19.6.

**Cause.** The app keeps its data on a separate encrypted disk (LUKS2), and every update needs 20 GiB free there. The disk was 40 GB, which turned out to be too small to keep that much space free.

**Fix.** I grew the disk without taking the app down:

1. In the Proxmox web interface, I resized the VM's data disk from 40 to 60 GB.
2. Inside the VM, I checked with `lsblk` that it saw the new size.
3. I grew the encryption layer with `cryptsetup resize`, then the file system with `resize2fs`.
4. `df -h` showed the new space, 39 GB free. The app kept running the whole time.

Later I also cleared out old Docker images and build cache, which freed another 14 GB.

**What I learned.** The pre-update check was worth having, because the update failed safely, with no downtime. To grow a disk like this, resize the virtual disk first, then the encryption, then the file system.

---

## 4. GitHub stopped running my CI jobs

**Area:** CI/CD, virtualisation · **Tools:** GitHub Actions, Hyper-V, Ubuntu Server, Docker

**What I saw.** The automated tests for one of my projects stopped running on GitHub. First the free monthly minutes ran out. Another day, jobs were cancelled with "The job was not acquired by Runner of type hosted even after multiple attempts".

**Cause.** I depended completely on GitHub's own runners. My tests are heavy, so the free minutes didn't last the month, and when GitHub's runners had problems I had no fallback.

**Fix.** I moved the tests to my own self-hosted runners:

1. First an Ubuntu Server VM in Hyper-V on my Windows PC, registered as a runner.
2. Later a dedicated always-on Ubuntu laptop, isolated from my home network (see entry 1).
3. A repository setting switches between my runners and GitHub's, so I can fall back by hand.
4. Pull requests from forks and Dependabot always run on GitHub's runners, so outside code never runs on my hardware.

Then I tuned the VM. I measured its memory over several test runs: it peaked at 3.8 GB of 8. So I switched it to Dynamic Memory (2 to 8 GB), which gives memory back to Windows between jobs. Docker's build cache had also grown to 45 GB, so the nightly cleanup now caps it at 10 GB.

**What I learned.** Have a fallback for anything you depend on, and measure before you decide how big a machine needs to be.

---

## 5. My web app was down for 9 hours after a nightly restart

**Area:** Monitoring, containers, incident · **Tools:** Docker Compose, ClamAV, health checks

**What I saw.** A web app I host was down from about 03:20 to 12:15. Before that, file uploads had been refused for about a day, and nothing alerted me.

**Cause.** The app scans uploaded files with ClamAV, an open-source virus scanner. For about 48 hours, ClamAV published no new virus signatures. The update tool was working fine and had nothing new to download, but my setup treated old signatures as a failure. After the nightly backup, the restart checked the scanner three times, failed each time, and left the app stopped.

**Fix.** Once fresh signatures arrived, I started the app again by hand. Then I changed the rules so this can't take the app down again:

- The nightly restart now accepts old signatures, so the app comes back up.
- Uploads still refuse old signatures, so no file gets through unscanned.
- The backup alert now reports old signatures, so I hear about it right away.

**What I learned.** Old signatures are a good reason to block uploads, but not to keep the whole app down. The refused uploads also went unnoticed for about a day because nothing alerted me.

---

## 6. SSH said "Permission denied" with the right key

**Area:** SSH, access · **Tools:** `ssh -v`, `known_hosts`

**What I saw.** Logging in to the laptop with my SSH key failed with `Permission denied (publickey)`, even though I had set the key up weeks earlier.

**Cause.** Wrong username. My workstation's `known_hosts` file showed I had connected to that host before, on the same day I created the key. So the key was fine, and the username had to be the problem.

**Fix.** I found the right username in my own notes. I didn't guess, because repeated failed logins on a hardened machine can get you locked out.

**What I learned.** `Permission denied (publickey)` doesn't tell you whether the key or the user is wrong. Use what the client already knows (`known_hosts`, `ssh -v`) to narrow it down before changing anything on the server.

---

## 7. VPN port forwarding hook got 403 Forbidden

**Area:** Containers, VPN · **Tools:** Docker Compose, REST API

**What I saw.** The VPN container got a forwarded port from the provider, but the hook that passes that port on to the download client failed with `403 Forbidden`.

**Cause.** Two things together. The download client asks for a login even from the same machine by default. And in its current version, the setting that turns that off is read from a different section of the config file than most guides show. In the old place, it's silently ignored.

**Fix.** I stopped the container, moved the setting to the section the current version reads, and started it again. Then I checked through the API that the listening port matched the forwarded port and was bound to the VPN interface.

**What I learned.** When a setting does nothing, check where the version you're running reads it, and confirm the result through the app itself.

---

## 8. Metadata lookups timed out

**Area:** Networking, diagnosis · **Tools:** `curl`, DNS

**What I saw.** An import page in one of my media apps kept loading for over an hour.

**Cause.** Not my network. DNS answered in milliseconds and the container had a working route out. When I timed the metadata service directly with `curl`, most requests got no answer within 60 seconds, while a few came back in about a second. The problem was on their end.

**Fix.** I stopped retrying and scheduled the import for later, with a script that retries one folder at a time and shows the matches before saving.

**What I learned.** Test each layer on its own (DNS, route, the remote service) before changing local settings. Here there was nothing to fix on my side, so I had to wait.

---

## 9. Disk failure and a partly lost library

**Area:** Storage, recovery · **Tools:** Python, shell scripts

**What I saw.** After I replaced a failed disk, some shows had folders but no episodes, and one file was a few megabytes instead of several gigabytes.

**Fix.** I wrote a script to check the whole library, about a thousand files. It counted video files per folder, flagged files far smaller than expected, and found duplicate episodes by season and episode number. I only removed a folder after confirming it had no video in it.

**What I learned.** A folder can be there without any episodes in it. Count the files that matter and check their sizes.

---

## 10. Library import skipped films that existed

**Area:** Automation, scripting · **Tools:** Python, REST API, `mv -n`

**What I saw.** My library manager imported 110 of about 125 films. A trilogy that played fine in Jellyfin was missing.

**Cause.** The library manager expects one film per folder. The trilogy was in one shared folder, and eight other films were loose files in the library root. Jellyfin handles both, so I hadn't noticed. My first search for the folder also missed it, because it was case sensitive.

**Fix.** I wrote a small Python script that uses the library manager's API. For each film, it looks it up by its database ID, checks that the title and year match, creates a `Title (Year)` folder, and moves the video and the files that belong to it with `mv -n`, which never overwrites. Then it triggers a rescan and prints which films now have a file. Nothing gets overwritten or deleted, except folders that end up empty.

**What I learned.** Check before moving files, and search without case sensitivity. Afterwards, confirm the result in the app as well as in the file system.

---

## 11. Download client lost its network after a VPN restart

**Area:** Containers, VPN · **Tools:** Docker Compose, cron, shell script

**What I saw.** Downloads stopped and the download client's web page wouldn't load, even though the VPN container said it was healthy.

**Cause.** The download client has no network of its own; it borrows the VPN container's. When the VPN container restarts, it gets a new network, but the client stays attached to the old one, which no longer exists. Docker doesn't fix that by itself.

**Fix.** I recreated the client, and it worked again. So it can't happen unnoticed again, I wrote a small guard script that cron runs every minute. If the VPN is healthy but the client can't see the VPN interface, it waits 20 seconds, checks again, and then recreates the client and writes a line to a log. The script: [media-stack/qbt-guard.sh](../media-stack/qbt-guard.sh)

**What I learned.** "Healthy" on one container says nothing about the containers that depend on it, so my script checks whether the client itself can see the tunnel.

---

## 12. DNS went down because its disk was full

**Area:** DNS, storage, LXC · **Tools:** Proxmox `pct`, `df`, `du`

**What I saw.** AdGuard Home had stopped. Its log said it couldn't write its config file: `no space left on device`.

**Cause.** The query log had grown to 1.1 GB on a small container disk. It was set to keep months of history, and nothing warned me as the disk filled up. When I restarted the container, it also came back without its network address.

**Fix.**

1. Grew the container's disk by 2 GB with `pct resize`.
2. Deleted the old query log and set it to keep 7 days instead.
3. Installed the standard network setup package, so the container gets its address back after every restart.
4. Rebooted the container to prove that everything comes up by itself.

I also added fallback DNS servers, so lookups keep working if one upstream fails.

**What I learned.** Logs need a size or age limit from day one. And after fixing something, reboot on purpose, so you find out now and not during the next power cut.

---

## 13. One indexer always timed out

**Area:** Networking, VPN · **Tools:** `curl`, HTTP proxy

**What I saw.** One indexer in my indexer app failed its test every time, while all the others worked.

**Cause.** My ISP blocks that site. From the laptop, `curl` to it timed out, but the same request from inside the VPN container answered right away.

**Fix.** The VPN container has a built-in HTTP proxy. I turned it on, kept it off the host's ports so only containers can use it, and set only that one indexer to go through it. Everything else still goes direct.

**What I learned.** Test from more than one place before blaming the app, and send only what needs it through the VPN.

---

## 14. Monitoring agent only listened on localhost

**Area:** Monitoring, systemd, Proxmox · **Tools:** `systemctl`, `ss`, `apt`

**What I saw.** I installed Glances on both Proxmox nodes for my dashboard graphs. On the first node, the dashboard couldn't reach it. On the second, `apt update` failed with `401 Unauthorized`.

**Cause.** Two separate things. On the first node, the package's own service was still running, and it only listens on localhost. My own service file wasn't loaded yet, because I hadn't told systemd to reload. On the second node, the Proxmox enterprise repositories were still enabled, and they need a paid subscription.

**Fix.** On the first node: `systemctl daemon-reload`, then a restart, and `ss` showed it listening on the network. On the second node: I disabled the enterprise repositories, after which `apt` worked and Glances installed.

**What I learned.** After editing a systemd unit, always run `daemon-reload`, then check with `ss` what is actually listening, not what the file says.

---

## 15. Password manager extension said my password was wrong

**Area:** Self-hosting, updates · **Tools:** server logs, `curl`, Rust/`cargo`

**What I saw.** The Bitwarden extension in Firefox said my email or password was wrong. The same account signed in fine on the web vault, and I wasn't sure if it only failed from home.

**Cause.** My Vaultwarden server was too old for the extension. The server log showed the extension's first request getting `404 Not Found`. Newer Bitwarden apps ask for the login settings from a new address, which Vaultwarden only added in version 1.36, and I was on 1.35.2. The extension then showed a generic "wrong password" message instead of the real error. Earlier failed attempts in the log were just typos, which made it look like a password problem.

**Fix.**

1. Backed up the database and settings first.
2. Built the latest Vaultwarden from source in the container and updated the web vault.
3. Checked that the new address answered, then signed in from the extension.

I also set the server's public address in its settings. It still said `localhost`, which some apps rely on.

**What I learned.** Read the server log before trusting the error message in the app. And a self-hosted server has to keep up with the official apps, because they update themselves and the server doesn't. I added nightly backups at the same time, see the README.

---

## 16. A fake episode that was really a program

**Area:** Media automation, security · **Tools:** qBittorrent, Prowlarr, Sonarr

**What I saw.** A new episode was downloading, but the files inside were an `.exe` and not a video.

**Cause.** It came from a public indexer through the automatic RSS feed. Anyone can upload to public sites, and fake episodes with a malicious program inside are a common trick. The library app only sees the release name, so it looked like a real episode.

**Fix.**

1. Removed the download and its files, and blocklisted the release so it won't be grabbed again.
2. Searched again, and a real copy came in from a private indexer.
3. Removed the public indexer, so only private ones are left.
4. Told the download client to never save executable file types, like `.exe`, `.scr`, `.bat` and `.msi`.

Nothing ran it. The laptop runs Linux, and the download was never opened.

**What I learned.** The library apps fetch whatever matches a name, and not every source is clean. Block file types that should never arrive at the download step.

---

## 17. Everything on the laptop went down at midnight

**Area:** Networking, Wi-Fi, monitoring · **Tools:** `docker logs`, `journalctl`, router logs, Uptime Kuma

**What I saw.** Just after midnight, monitoring alerted that every service on the runner laptop was down. They all came back within 2 to 3 minutes on their own. I had opened and closed the laptop lid around the same time, so I wasn't sure what caused it.

**Cause.** I went through it one layer at a time:

1. **The laptop was awake.** Container logs kept going without a gap and just said "network unreachable". The lid switch is set to do nothing.
2. **Wi-Fi dropped.** The system journal showed the router disconnecting the laptop, then the network name disappearing completely for about 2.5 minutes.
3. **The wired network stayed up.** My desktop, wired through the switch to the same router, never lost its connection. An outside website check also alerted, because the internet itself was gone for about a minute.
4. **The router updated itself.** Its log showed an automatic firmware update starting at that exact time. The update restarts the Wi-Fi radios.

After the Wi-Fi came back, the VPN reconnected and my guard script recreated the download client.

**Fix.** Moved the router's automatic updates from nightly to Sunday at 04:00. I also gave every server a fixed address in the router while I was there.

**What I learned.** Check each layer before guessing: is the machine awake, is the link up, is the router up. The lid was a red herring. Wi-Fi is the weak link for anything that acts as a server, so the laptop should be on a cable.

---

## 18. The laptop's Wi-Fi kept crashing after the router changed channel

**Area:** Networking, Wi-Fi, Linux drivers · **Tools:** `journalctl`, `iw`, UniFi logs, systemd timers, Bash

**What I saw.** The runner laptop had been stable for a month. Then it started dropping off the network several times a day and took every container on it down. Often only a restart brought it back.

**Cause.** The kernel log showed the Wi-Fi chip's own firmware crashing and restarting, over 200 times in six days (`iwlwifi: Microcode SW error detected`, Intel AX201). I ruled things out one at a time:

1. **Wi-Fi power saving** was already off.
2. **Turning off Wi-Fi 6** made no difference, so I undid it.
3. **My own changes and system updates** didn't line up with the first crash.
4. **The router's log** showed the match. The router picks its own 5 GHz channel, and it had moved from channel 36 to 149 one second before the first crash. It stayed on the high channels (149 to 157) from then on. In the month before, it had only used channels 36 to 48, without a single crash.

**Fix.**

1. Locked the router's 5 GHz Wi-Fi to channel 36. The laptop came back within about a minute, without a restart.
2. Added a small systemd timer on the laptop as a safety net. If neither the NAS nor the internet answers, it resets the Wi-Fi chip and reloads the driver, and restarts the laptop as a last resort. My first version pinged the router to see if it was online, but the laptop's own firewall blocks that, so it could never see that the Wi-Fi was fine. Now it checks connections the firewall allows.
3. Made the download client's guard script wait for the NAS before it starts containers after a restart.

**Result.** No crashes in the 3 days and 18 hours that followed.

**What I learned.** Find the exact second a problem started, then check what other devices logged at that second. The laptop's log showed what broke, but the reason was in the router's log. And test a repair script on a healthy system too, because mine thought working Wi-Fi was offline.

---

## 19. My password backup failed for 30 nights without a word

**Area:** Backups, Linux, cron · **Tools:** cron, `pct`, Bash, SQLite

**What I saw.** Nothing, and that was the problem. I was looking up when my jobs run, to put them in my dashboard's calendar, and found the same line 30 times in the log of the nightly Vaultwarden backup: `pct: not found`. The only copy on the NAS was the one I made by hand on the day I set it up.

**Cause.** `pct` is in `/usr/sbin`. My own shell looks there, so the script worked when I tested it. Cron uses a shorter list of folders, `/usr/bin:/bin`, and never found the command. The errors went to a log file that nobody reads.

The monthly Proxmox backup still had the whole container, so I was never without a backup. But the newest one was almost four weeks old.

**Fix.**

1. Added a `PATH` line to the cron file.
2. Ran the job with the same small environment cron gives it, instead of my own shell.
3. Opened the new copy, ran SQLite's integrity check on it and checked that my newest entries were in it.

**What I learned.** Test a scheduled job the way the scheduler runs it, not from my own shell. And a backup that only writes to a log can fail for a month. It should report when it works, so that silence raises the alarm.

---

## 20. A node was 81% full, but half of it was empty

**Area:** Storage, Proxmox, LVM · **Tools:** `lvs`, `df`, `du`, `pct fstrim`

**What I saw.** The container storage on node 2 was 81% full. Jellyfin's container used 97 GB of it, but inside the container there were only 32 GB of files.

**Cause.** The storage is an LVM thin pool: a guest only takes space when it writes something. When it deletes a file, the space only comes back if the guest says so with a "trim". Jellyfin writes and deletes large temporary video files all the time. An unprivileged container isn't allowed to trim its own disk, so its weekly `fstrim` timer is skipped without an error, and the pool only grew.

This matters because the guests are promised more space than the pool has. If a thin pool gets completely full, every guest on it can get write errors, not just the one that filled it.

**Fix.** Ran `pct fstrim` from the host for each container. It took under 30 seconds with everything running, and the pool went from 81% to 41%. No files were deleted.

A systemd timer on the node now does this every Wednesday at 05:00 for all running containers: [storage/](../storage/). Each run adds one line to a log with how full the pool was before and after. In a month or two that shows how fast the empty space builds up, and if once a week is the right rhythm.

**What I learned.** With thin provisioning, "used" in the guest and "used" on the host are two different numbers, so compare them before buying a bigger disk. I also looked at shrinking the host's own partition to make room, which would have meant taking the node offline for a problem that wasn't a lack of space.
