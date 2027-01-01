# Homelab

This is my home lab. I built it to learn Linux, virtualisation and networking hands-on, and I run and maintain it myself. It's a work in progress, so it changes as I learn new things and add hardware.

Here I write down what I run, why I set it up the way I did, and the problems I've had to solve along the way. Passwords, keys, domain names and IP addresses are left out.

Last updated: January 2027.

## Overview

```mermaid
flowchart TB
    internet((Internet))
    router[Router / gateway]
    switch[8-port unmanaged switch]
    internet --- router
    router --- switch

    subgraph cluster[Proxmox VE 9 cluster]
        direction LR
        node1[Node 1<br/>i5-7300U, 16 GB<br/>10 LXC, 3 VM]
        node2[Node 2<br/>i5-8500T, 8 GB<br/>4 LXC, 1 VM]
        node3[Node 3<br/>planned]:::planned
    end

    nas[(NAS<br/>OpenMediaVault<br/>NFS + SMB)]

    subgraph laptop[Ubuntu laptop, isolated from LAN by nftables]
        runners[GitHub Actions<br/>self-hosted runners]
        media[Media stack<br/>Docker Compose]
        books[Tsundoku<br/>reading list]
        vpn{{VPN tunnel}}
        media --- vpn
    end

    ws[Workstation, RTX 3070<br/>dual boot Windows 11 / CachyOS<br/>daily driver]

    mac[MacBook Air M3<br/>admin client]

    switch --- cluster
    switch --- nas
    switch --- ws
    router -. Wi-Fi .- laptop
    mac -. Tailscale, SSH .-> cluster
    mac -. web interface .-> nas

    cluster -- backups, ISOs, media --> nas
    media -- NFS, one port --> nas
    media -- one port --> node2
    vpn -.-> internet

    classDef planned stroke-dasharray: 5 5
```

## Hardware

| Machine | Hardware | What I use it for |
| --- | --- | --- |
| Router | UniFi Express 7 | Gateway, Wi-Fi and DHCP |
| Switch | 8-port unmanaged switch | Wired connections for the servers and workstation |
| Proxmox node 1 | Mini PC, Intel i5-7300U, 16 GB RAM | Core services and VMs for my own projects |
| Proxmox node 2 | Mini PC, Intel i5-8500T, 8 GB RAM | Media services, pages for my own projects and a backup VM |
| Proxmox node 3 | Mini PC | Joining the cluster next |
| NAS | HP MicroServer Gen7 (AMD Turion II Neo N54L), 2 GB RAM, 3 data disks and 1 parity disk (11.5 TB raw) | OpenMediaVault 7, NFS and SMB shares |
| Laptop | Ubuntu 26.04, always on | GitHub Actions runners and Docker |
| Workstation | Ryzen 5 7600X, 32 GB RAM, RTX 3070 | Daily driver and admin, on CachyOS (KDE Plasma) |
| MacBook Air M3 | Apple M3 | Admin laptop: Tailscale, SSH and web interfaces |

I also have two domains pointing at the lab, with DNS managed in Cloudflare.

## Proxmox cluster

Two mini PCs run as one Proxmox VE 9 cluster, so I can manage both from the same interface. A third node is on the way.

- I run services in LXC containers by default. They use little memory, which matters on small hardware, and one service per container makes each one easy to back up or move.
- I use VMs when I need a full kernel or more isolation, like test and backup machines for my own projects.
- Both nodes use the NAS as shared storage for backups, ISO images and templates.
- Backups of every guest run once a month with `vzdump` and are stored on the NAS.
- Guest disks are thin provisioned, so together they are promised more space than the disk has. Containers can't hand back the space of deleted files by themselves, so a weekly timer on node 2 does it with `pct fstrim` ([storage/](storage/)): see [troubleshooting entry 20](docs/troubleshooting.md#20-a-node-was-81-full-but-half-of-it-was-empty).

### What runs on it

| Area | Service |
| --- | --- |
| Remote access | Tailscale |
| Reverse proxy and TLS | Nginx Proxy Manager |
| DNS filtering and local names | AdGuard Home |
| Passwords | Vaultwarden |
| Monitoring | Uptime Kuma, Glances |
| Dashboard | Homepage |
| Documentation | BookStack |
| Media | Jellyfin, Audiobookshelf |
| Utilities | Actual Budget, Stirling-PDF |
| My own projects | Yagura (overview of my AI sessions), project pages for my courses, and test, staging and backup VMs |

Everything runs in LXC containers, except my test, staging and backup machines, which are VMs.

## Network

A UniFi Express 7 is my gateway and Wi-Fi access point. An 8-port unmanaged switch behind it connects the wired machines. The runner laptop is on Wi-Fi for now.

- The main LAN holds the lab. Guests get their own network on a separate VLAN, isolated from the LAN, with client isolation so guest devices can't see each other either.
- Guests can't reach my AdGuard server, so their network hands out public DNS servers directly. Before I changed that, guest devices waited on a DNS server they weren't allowed to reach, and every lookup was slow.
- Every server, node and service container has a DHCP reservation, set to the address it already had, so nothing in my configs had to change. Phones and laptops still get addresses from the pool.
- Router firmware updates install on Sunday at 04:00. The default nightly update once dropped the Wi-Fi at midnight and took the media stack offline: see [troubleshooting entry 17](docs/troubleshooting.md#17-everything-on-the-laptop-went-down-at-midnight).
- The router used to pick its own 5 GHz channel. When it moved to a higher one, the runner laptop's Wi-Fi chip began crashing several times a day, so the channel is now locked: see [troubleshooting entry 18](docs/troubleshooting.md#18-the-laptops-wi-fi-kept-crashing-after-the-router-changed-channel).

## DNS and local names

AdGuard Home is the DNS server for the whole network. It blocks ads, trackers and known malicious domains.

- Lookups go out over DNS-over-HTTPS to two providers, with plain fallbacks if both fail.
- DNSSEC is on, so forged answers are rejected.
- I block with a general ad list, two well-known community lists and a threat-intelligence list for phishing and malware domains.
- Instead of remembering IP addresses and ports, I type names like `homepage.home`. AdGuard points them at the reverse proxy, which forwards each one to the right service. Those proxy entries only accept connections from my home network and Tailscale.
- The few public addresses accept traffic from Cloudflare, my home network and Tailscale, so nobody can skip Cloudflare by going straight to my IP.

## Password manager backups

Vaultwarden holds all my passwords, so it gets its own nightly backup on top of the regular Proxmox backups:

- At 03:30, the Proxmox host asks the Vaultwarden container for a fresh copy. The container uses SQLite's own backup function, so the copy is consistent while the server is running, and checks it before packing it.
- The host moves the copy to its own folder on the NAS, readable by root only, and keeps 30 days.
- The passwords inside are still encrypted with my master password, so a copy on its own is useless to someone else.

For its first month this job failed every night without telling me: see [troubleshooting entry 19](docs/troubleshooting.md#19-my-password-backup-failed-for-30-nights-without-a-word).

The scripts: [vaultwarden/](vaultwarden/)

## Homepage dashboard

My browser start page is a [Homepage](https://gethomepage.dev) dashboard in its own LXC container. It has two tabs:

- **Home:** quick links, weather, search, the book I'm reading now, what's downloading, the media apps, a speed test, VPN status and the state of both Proxmox nodes.
- **Lab:** live CPU, memory and temperature graphs per node, NAS disk use, every Proxmox guest and every container on the laptop.

I set it up so the dashboard can look but not touch:

- Proxmox uses an API token with read-only rights.
- Each node runs Glances, a small monitoring agent, for the live graphs.
- The laptop's Docker is reached through a socket proxy that only allows listing containers and reading stats, and a firewall rule lets only the dashboard reach it.
- The VPN container's status API needs a key, and that key only opens three read-only routes.
- All keys live in an `.env` file next to the dashboard, not in its config files.

The page also has a "Coming up" calendar. It shows new episodes and films, my Outlook calendar and the homelab's own jobs, like backups and router updates. Those jobs are in a small iCal file next to the dashboard, so I can see that something runs tonight before I restart a machine.

The background is an original mecha hangar I drew as an SVG.

## NAS

My NAS runs OpenMediaVault and shares storage over NFS for Linux and SMB for Windows. I use it for three things: Proxmox backups, ISO images and templates, and my media library.

Three data disks of different sizes (1.5, 2 and 4 TB) are pooled into one 7.4 TB share with mergerfs, and a fourth 4 TB disk holds SnapRAID parity, which is checked weekly. The disks fill fairly evenly, so I don't rebalance by hand: moving files would only force a big parity resync.

The hardware is old, so I'm keeping it on OpenMediaVault 7 with security updates and plan to replace it within a year instead of upgrading.

Downloads and the media library sit on the same share, so a finished download is renamed into place instead of copied.

Earlier this year a disk failed and I lost some media. Since then I check the library with a script (missing files, duplicates, odd folders) instead of trusting what the folders look like.

## CI runner laptop

An always-on Ubuntu laptop runs my self-hosted GitHub Actions runners. Runners run code from my repositories, so I treat this laptop as untrusted and keep it away from the rest of my network:

- SSH is off by default. When I turn it on for maintenance, it accepts keys only, no passwords.
- An nftables firewall blocks every connection from the laptop to my home network. It can still reach the internet and use the router for DNS.
- A systemd service loads the firewall rules at boot, and a timer checks them every minute, so they come back if something removes them.
- There are only two exceptions: one port to the NAS for NFS, and one to Jellyfin.

## Docker Compose media stack

The laptop also runs a media stack of nine containers, all defined in one Compose file. I moved it here from the cluster to free up memory on the small nodes.

Things I set up on purpose:

- **VPN kill switch.** The download client has no network of its own. It shares the VPN container's network, so if the VPN goes down, it has no connection at all.
- **Automatic port forwarding.** When the VPN gives me a forwarded port, a hook updates the download client, so I don't have to fix it by hand after a reconnect.
- **NAS as a Docker volume.** The media share is mounted over NFS from the Compose file. If the NAS is down, the containers won't start, instead of quietly filling up the laptop's disk.
- **No secrets in the file.** Passwords live in an `.env` file that isn't committed. The VPN login is mounted as files instead of environment variables, because anything that can inspect a container can read its variables.
- **Self-healing download client.** If the VPN container restarts, the download client is left with no network. A small script checks every minute and recreates it when that happens: [media-stack/qbt-guard.sh](media-stack/qbt-guard.sh)
- **No programs in downloads.** The download client refuses to save executable file types like `.exe`, `.scr` and `.bat`. A fake episode once turned out to be an `.exe`, so I also stopped using public indexers.
- **New files show up within minutes.** The library apps tell Jellyfin to scan after each import. Jellyfin waits 3 minutes first, so the NAS has time to show the new folder.
- **Room for streaming.** Downloads are capped at 60 Mbps down and 40 up, so remote Jellyfin streams always have room on my 100 Mbps line.
- **Subtitles that fit.** Bazarr uses two subtitle sources, skips files that already have subtitles, and syncs each download to the audio.
- **Alerts in Discord.** The library apps post to a Discord channel when a download needs a manual decision, on health problems and on upgrades.
- **Speed test.** A speed test runs every 6 hours, and the result shows on my dashboard.
- **Same user everywhere.** All containers run as the same user and group that owns the NAS share, so files one app writes can be read by the others.

The Compose file: [media-stack/docker-compose.yml](media-stack/docker-compose.yml)

## Reading list

[Tsundoku](https://github.com/EERON36/tsundoku) is a want-to-read list I built myself. It runs on the laptop as its own small container, next to the media stack.

- I post a title and author in a Discord channel. A bot finds the book, saves it with its cover and replies to confirm.
- A web page lists what I want to read, what I'm reading and what I've finished.
- Once a week it checks the series I've read from, and posts in Discord when the next book is out.
- It has a small JSON endpoint, so my dashboard shows the book I'm reading now and how many are waiting.

The code, setup and screenshots are in its own repository.

## Yagura

Yagura (Japanese for watchtower) is a page I use to keep track of several AI coding sessions at once: what each one is working on, and which one is waiting for an answer from me. It runs in its own small LXC container on node 2, so it stays up when my workstation is off.

- It is plain Python with nothing extra to install, and needs about 30 MB of memory.
- It only answers my home network and Tailscale. Other connections are closed before anything they send is read. It is not behind the reverse proxy or Cloudflare, because it shows private work.
- It can't start anything. My workstation sends it news with a key, and it never connects back, so a mistake in the page can't become a way into my computers.
- The service runs as its own user without a login, and systemd only lets it write to its own data folder.
- A script sets up the container and updates the program. I tested it against a fake Proxmox first, and the real one still found a mistake: my script's strict file permissions also applied to the folder Proxmox makes for a new container, so it couldn't unpack the system into it.

## Local AI models

Nothing is running at the moment. Before I moved my workstation from Kubuntu to CachyOS, I ran AI models locally on it, with no cloud services involved:

- **Windows:** ComfyUI for image generation, kohya for LoRA training, and Qwen3-TTS for speech
- **Kubuntu:** LM Studio running Qwen3-Coder to help with code

The graphics card has 8 GB of memory, and that decides which models fit if I set it up again.

## Work laptop

I moved my work laptop from Windows to Fedora with KDE Plasma. It drives a 3440x1440 ultrawide and a second, vertical monitor, and has to stay smooth with the desktop zoomed in. It has only integrated Intel graphics, so I measured first and changed things one at a time:

- Fedora leaves some video formats out of its driver. With Intel's full driver from RPM Fusion, a 1440p AV1 test clip went from 51% of a processor core to 4%.
- I use my own KDE plugin, [Zoom per Screen](https://github.com/EERON36/kwin-zoom-per-screen), which zooms one monitor at a time. Its sharp text scaling kept the graphics chip at 100% and made video choppy. The cause was a color conversion that ran up to 21 times for every pixel. Running it once made the scaling about three times faster, and the text looks the same.
- Wi-Fi power saving added delay to everything I do over remote desktop. With it off, the average delay to my router went from 19 ms to 3 ms.
- My workstation and the laptop share two monitors. A shortcut runs `kscreen-doctor --dpms off`, which turns off the screens on one computer, and the monitors then find the other one by themselves.
- The zoom plugin has to be rebuilt after Plasma updates. A small check at login turns on KDE's own zoom if mine didn't load, so I'm never without it.
- The rest is set up like my computer at home, with automatic window tiling, the same shortcuts and terminal tools, and a bright frame around the active window. Charging stops at 80%, because the laptop is nearly always plugged in.

I set it up over SSH from my workstation, and wrote down every change with how to undo it.

## Troubleshooting log

I keep notes on real problems I've run into: what happened, why, how I fixed it and what I learned. You can read them in [docs/troubleshooting.md](docs/troubleshooting.md).

## What's next

- Add the third Proxmox node to the cluster
- Replace the NAS with newer hardware
- Limit the NAS share the runner laptop can reach to media only
- Back up the media stack settings to the NAS on a schedule
- Write down my backup and restore steps, and test a full restore
- Keep an encrypted Vaultwarden export somewhere outside the house
- Move the runner laptop from Wi-Fi to a cable, since it acts as a server
- Make monitoring wait a few minutes before alerting, so short blips don't page me
