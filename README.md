# ⚡ SysScope — your whole Windows PC, in one beautiful page

**Task Manager just got retired.** SysScope is a fast, light-themed dashboard that shows *everything* about your Windows machine in a single web page: CPU per-core load, RAM, processes, disks, GPU, network, battery health, services, security posture, event log — and a lot more. No advisors, no accounts, no telemetry. Just your PC, at a glance.

![SysScope dashboard — KPIs, CPU and memory](docs/hero.png)

![SysScope processes — live CPU, memory, I/O and kill buttons](docs/processes.png)

![Windows](https://img.shields.io/badge/Windows-10%20%7C%2011-blue?logo=windows) ![Node.js](https://img.shields.io/badge/Node.js-%E2%89%A518-green?logo=node.js) ![PowerShell](https://img.shields.io/badge/PowerShell-5.1%20built--in-5391FE?logo=powershell) ![Dependencies](https://img.shields.io/badge/npm%20dependencies-zero-brightgreen) ![License MIT](https://img.shields.io/badge/License-MIT-yellow)

> **TL;DR** — Download the ZIP from [Releases](https://github.com/oddy2112/pc_systemstaus_sysscope/releases/latest), unzip, double-click **`launch.bat`**. That's it.

---

## 🚀 Quick start (2 minutes)

### Option A — easiest: download the release ZIP
1. Go to **[Releases → latest](https://github.com/oddy2112/pc_systemstaus_sysscope/releases/latest)** and download `SysScope-1.0.1.zip`.
2. Unzip it anywhere (e.g. Desktop).
3. Double-click **`install.bat`** — it checks for [Node.js](https://nodejs.org/) and installs the LTS version for you if missing.
4. Double-click **`launch.bat`** — collector starts, browser opens at **http://127.0.0.1:8917/**. 🎉

### Option B — clone with Git
```powershell
git clone https://github.com/oddy2112/pc_systemstaus_sysscope.git
cd pc_systemstaus_sysscope
.\install.bat   # once — installs Node.js if needed
.\launch.bat    # every time you want SysScope
```

### Option C — just peek at the page
Open `index.html` directly in your browser: you’ll see the browser-side metrics and a banner telling you to run `launch.bat` for full live Windows data (browsers can’t read processes/WMI directly — that’s what the tiny local collector is for).

**Requirements:** Windows 10/11 · Node.js 18+ (the installer fetches it) · that’s all. PowerShell 5.1 is already on your PC. **Zero npm dependencies** — nothing to `npm install`, nothing to compile.

---

## 🔍 Everything you get to see

| Section | Highlights |
|---|---|
| **Overview strip** | CPU, RAM, disk, GPU, network, battery, process totals — with live sparklines |
| **CPU** | Overall % + a bar for *every* logical core, DPC/interrupt time, context switches, system calls; cores/threads, cache, socket, virtualisation/SLAT/DEP |
| **Memory** | Used/committed/cache/standby, kernel pools, page faults & paging rates, physical DIMM modules, pagefiles |
| **Storage** | Every volume with usage bars, physical SSD health (wear, temp, power-on hours, errors), partitions, live per-disk I/O + latency |
| **GPU & display** | Adapter/VRAM/driver, live engine utilisation, monitors (incl. physical size), audio & input devices |
| **Network** | Adapters, MAC/IPs/DHCP/DNS/gateway, Wi-Fi SSID/signal/band/channel/security, live throughput, TCP states, **listening ports with owning process** |
| **Processes** | ~350 processes with real sampled CPU %, memory/private/peak, I/O read/write rates, page faults, threads, handles, window titles — **searchable, sortable, killable** |
| **Services & drivers** | Running/stopped counts, running services, loaded drivers |
| **Battery & power** | Charge %, estimated runtime, design vs full-charge capacity, **wear level**, cycle count, active power plan, sleep states |
| **Security** | Defender toggles + signature age, firewall profiles, Secure Boot, TPM, BitLocker, licence status, pending reboot, latest hotfixes |
| **System & host** | Model, serial, motherboard/BIOS, OS build, install & boot times, boot duration, locale/timezone |
| **Startup & tasks** | Startup entries and upcoming scheduled tasks with last results |
| **Software & runtimes** | Installed programs (recent first) + Node/Python/Git/.NET etc. found on PATH |
| **Event log** | System/Application error & warning counts (24 h) + most recent errors |
| **Folders & misc** | Profile folder sizes (Desktop…Downloads…Temp), Recycle Bin, thermal zones, hosts entries, fonts, default browser, NTP status |
| **Devices** | USB, Bluetooth, printers |
| **This Browser** | GPU via WebGL, JS cores/memory, screen, battery API, connection, storage estimate, page-load timings, live FPS meter |
| **Environment** | A small allowlist of non-secret system variables and the full PATH list |

Navigation pills at the top jump to any section; `⟳ Refresh` forces a live pull, `⟳ Hardware` re-collects the slow inventory.

---

## 🔒 Private by design

- The collector binds to **`127.0.0.1` only** and accepts requests only for its exact local host/origin; cross-origin browser requests are rejected.
- **No telemetry, no accounts, no cloud, and no external IP/geolocation lookup.** SysScope's monitoring data stays on your machine.
- **Zero npm dependencies** — the server uses only Node’s standard library, and the collectors are plain PowerShell you can read yourself.
- The **Kill** buttons act only on your own PC, ask first, and refuse to kill the collector itself.
- Some metrics (TPM details, battery design capacity, SMART wear, thermal zones) need administrator rights or firmware support; SysScope says *“needs admin / not exposed”* instead of inventing numbers.

---

## 🧩 How it works

```
index.html  ──polls every 5s──▶  server.js (127.0.0.1:8917)
   ▲                                  │
   └──────── JSON ────────────────────┤
                                      ├─▶ dyn.ps1     live counters + process sampling (~5 s)
                                      └─▶ static.ps1  hardware/OS inventory (cached 10 min)
```

| File | Role |
|---|---|
| `index.html` | The entire UI — light, compact, dependency-free |
| `server.js` | Zero-dependency local server + API (`/api/dynamic`, `/api/static`, `/api/kill`, `/api/health`) |
| `dyn.ps1` | Fast live collector: perf counters, per-process CPU/IO, TCP, GPU engines, battery |
| `static.ps1` | Slow inventory: hardware IDs, disks, security, software, events, folders… |
| `launch.bat` / `install.bat` | One-click start / Node.js check-and-install |

Want different data? Edit the `.ps1` collectors — they’re documented by section and output plain JSON.

---

## 🛠 Troubleshooting

- **“Node.js was not found”** — run `install.bat`, then **close and reopen** the terminal/folder window (so PATH refreshes), then `launch.bat`.
- **Port 8917 already in use** — run `set PORT=8920 && node server.js` in the folder, then open <http://127.0.0.1:8920/> (the page follows whatever port served it).
- **Page shows the “collector not connected” banner** — the collector isn’t running. Start `launch.bat`; the page auto-connects (and auto-reconnects) on its own.
- **Hardware details say “Collecting…” for ~30 s** — normal on first load; the inventory is cached for 10 minutes after that. Hit `⟳ Hardware` to force a refresh.
- **Execution-policy complaints** — you don’t need to change any system policy: the launcher passes `-ExecutionPolicy Bypass` for its own processes only.
- **Antivirus flags the scripts?** They’re unsigned local PowerShell — read them yourself (they only query WMI/perf counters and print JSON). False positives can happen with script-based collectors; you can also run everything from source.

---

## 🤝 Contributing & license

Issues and PRs welcome — especially new collectors (GPU temps via vendor APIs, SMART details, per-core frequencies…). Keep the collectors dependency-free and the UI light.

Released under the [MIT License](LICENSE).

---

⭐ **If SysScope saved you a dozen Task Manager / `msinfo32` / `resmon` tabs, a star helps other Windows tinkerers find it.**
