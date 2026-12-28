# guest-portal

The guest Wi-Fi I built for our home. Guests join, an 8-bit login page opens, and a 6-digit code or a QR lets them in.

![The login page by day, and at night after a guest has connected](docs/login.png)

It runs on the router itself, on OpenWrt, as plain shell scripts.

- **Codes:** a new one every day, one for each visit, or a master code that lasts 7 days
- **QR:** a guest shows it, I scan it and let the device in
- **Dashboard:** who is online, how fast they are right now, how long they stay, speed limits, my own devices
- **Telegram bot:** the same from a chat, if you want it

<img src="docs/dashboard.png" alt="The dashboard with made-up guests" width="402">

> This is a personal project. You are welcome to clone it or fork it, but I don't offer support or take requests. I only use it on one router, an ASUS RT-AX52 with OpenWrt 25.12.

## Before you install

The installer does not make your guest network. It stops, without changing anything, if the network or the rules that keep guests out are missing. On the router you need:

1. **A guest network** called `guest`, on a bridge called `br-guest`, with its own open Wi-Fi. Mine uses 192.168.50.1.
2. **A firewall zone for it.** Input: reject. Forward: only to `wan`. Then allow these from guests to the router: DHCP (UDP 67), DNS (port 53) and the login page (TCP 2080). Don't allow 2081 and 2082, which are the preview and the dashboard.
3. **The rules that keep guests out until they sign in.** From this folder, after cloning it below:

   ```
   scp -O examples/30-guest-portal.nft root@192.168.1.1:/etc/nftables.d/
   ssh root@192.168.1.1 'fw4 check && fw4 reload'
   ```

   `examples/50-guest-dns.nft` is optional. It gives guests AdGuard's family DNS.

On your computer you need `git`, `ssh`, `curl` and `xmllint`. macOS has them all.

## Install

```
git clone https://github.com/dhanmina/guest-portal.git
cd guest-portal
sh deploy.sh prod
```

It asks for your router's address once. It tries the new version in an empty folder on the router first, and puts the old one back if a check fails.

Then do these once:

```
ssh -t root@192.168.1.1 guestctl password
ssh root@192.168.1.1 "uci set firewall.guest_restore=include; uci set firewall.guest_restore.type=script; uci set firewall.guest_restore.path=/etc/guest-portal/restore.sh; uci set firewall.guest_restore.fw4_compatible=1; uci commit firewall"
```

The first sets the dashboard's password. The second keeps guests signed in when the firewall restarts.

## Open the dashboard

On your home Wi-Fi, go to `http://192.168.1.1:2082/dashboard`, with your own router's address. The installer also prints it at the end. Save it as a bookmark, or add it to your phone's home screen.

## Settings

Your name, as guests see it, is in `/etc/config/guest-portal` on the router. After a change, run `guestctl settings`.

## Working on it

`main` is what guests see. `dev` is where I design. Only the built files in `dist/` go to the router.

| Command | What it does |
|---|---|
| `sh build.sh` | Builds and checks `dist/prod` and `dist/dev` |
| `sh deploy.sh dev` | Preview at http://ROUTER:2081/login (home network only) |
| `sh deploy.sh prod` | Goes live. Needs `main` with everything committed. Backs up the old page first |
| `sh deploy.sh rollback` | Puts the previous live page back |
| `sh deploy.sh backup` | Saves everything on the router to ~/Documents/guest-backups and /root/good-latest.tar.gz (prod does this by itself) |

Edit `src/page.html`, `src/style.css` and `src/messages.sh`.
The level, robot, tower and coins are drawn by `tools/scene.py`. After changing it, run `tools/make-assets.sh`.
Guests have no internet before login, so do not link outside fonts, images or scripts.
Tags must be closed and attributes quoted. `build.sh` checks this.

## Dashboard

- Real one: http://ROUTER:2082/dashboard (home network, needs a password)
- Dev one with made-up guests: http://ROUTER:2081/dashboard
- Set or change the password: `ssh -t root@ROUTER guestctl password`

Source is in `src/dash/`. `guestctl` runs on the router and keeps the guest list in `/etc/guest-portal`.
In Devices, Speed limits one of your own devices, down and up (`guestctl limit MAC MBPS` does the same). It needs the packages `tc-full` (or `tc-tiny`), `kmod-ifb` and `kmod-sched-flower`.
Cron runs `guestctl tick` every minute: it signs out guests whose time is up and makes the new daily code after midnight.

## Telegram bot

`guestbot` on the router works with buttons: send `/menu`. It answers only the owner's own Telegram account. It writes first only when a guest taps the QR, when someone may be guessing codes, and at 6 PM when a visit with connected devices ends that night. Typed commands still work, `/help` lists them.

- Turn it on: `ssh -t root@ROUTER guestbot setup` (asks for the bot token, which stays in `/etc/guest-portal/bot`)
- Turn it off: `ssh root@ROUTER guestbot off`

Source: `src/bot/`. The service file is `src/router/guestbot.init`.

## All settings

`/etc/config/guest-portal` on the router: your name, the Wi-Fi's name, tries, addresses, ports, Telegram on or off. After a change: `guestctl settings`. The first install fills it in by looking at the router.

| On the router | What is in it |
|---|---|
| `/usr/lib/guest-portal/` | The programs and pages. `guest/` and `admin/` are separate, so guests can never reach the dashboard |
| `/etc/config/guest-portal` | The settings. Nothing secret |
| `/etc/guest-portal/` | Codes, guests, the dashboard password and the bot token. Only root can read it |

## Where things are

| Part | Files |
|---|---|
| Login page | `src/login.sh` (request), `src/check-prod.sh` and `src/check-dev.sh` (who may in), `src/messages.sh` (every line it says), `src/page.html`, `src/style.css` |
| Guests, visits and codes | `src/guests/`, used by the dashboard, `guestctl` and the bot. `actions.sh` has everything they can do, and `files.sh` explains the saved files |
| `guestctl` | `src/dash/guestctl.sh` |
| Dashboard | `src/dash/dash.sh` (request), `login.sh` (password), `state.sh` (its data), `dash.html`, `dash.css`, and `page/` for the buttons and lists, one file for each part of the page |
| Router or made-up data | `src/dash/env-prod.sh`, `src/dash/env-dev.sh` |
| Telegram bot | `src/bot/`: `guestbot.sh` (start), `service.sh` (listening and setup), `alerts.sh` (when it writes first), `commands.sh` (typed), `buttons.sh`, `devices.sh`, `visits.sh`, `letin.sh` and `undo.sh` (buttons) |
| Settings | `src/settings.sh` (defaults), `src/router/make-settings` (reads the config) |
| Installing | `src/router/install.sh`, `preview.sh`, `web.sh` (web server) |
| Pixel art | `tools/scene.py`, then `tools/make-assets.sh` |

`build.sh` joins them into the single files in `dist/`. Only those go to the router.

Run `sh tools/format.sh` before a commit, so the code always has the same shape. It uses shfmt, prettier and ruff.

## Tests

`sh tests/run.sh` builds everything and tries it in an empty folder with a pretend Telegram, about half a minute. It needs Linux, python3 and BusyBox 1.36 or newer (`BUSYBOX=/path/to/busybox`), because the router uses BusyBox.

Keep the requests that phones repeat cheap: `guestctl inside` (every 2 seconds for each QR) and the dashboard's `peek` (every 2 seconds) start as few programs as possible.

## License

MIT, see [LICENSE](LICENSE). The fonts inside the pages, Press Start 2P and VT323, have the SIL Open Font License. Their licenses are in `tools/`.
