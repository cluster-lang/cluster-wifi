# `cl-wireless` (`cluster-wifi`)

> **Status:** This project is under active development — new features will be continuously added over time, and it is **ready for testing and real-world use**.

> **OS Support:** Ready to use on **Linux (Debian 12/13 / Ubuntu x86_64)**.
>
> *Project status: Active development — more features are continuously being added.*

A fast, lightweight, **210 KB** native Wi-Fi, Bluetooth, and Multi-Link Guard CLI/TUI written in **pure Cluster** — with direct Linux kernel `AF_NETLINK` (`nl80211`), `/dev/rfkill`, `ioctl`, and `wpa_supplicant` UNIX socket support.

---

## Quick Start (Clone & Run)

```bash
git clone https://github.com/cluster-lang/cluster-wifi.git
cd cluster-wifi
./build.sh
./bin/cl-wireless --help
```

---

## Key Features

- **Sub-Millisecond Telemetry (`wifi status`, `wifi hw-info`, `wifi watch`, `rfkill`):** Reads `/proc/net/wireless`, `/sys/class/net/<iface>`, and `/sys/class/rfkill` directly in **0.60 ms** (**15.9× faster than `nmcli`**).
- **Direct Kernel & Socket Integration (`kernel-probe`, `rfkill block|unblock`):** Talks directly to Linux `AF_NETLINK` (`nl80211`), `AF_BLUETOOTH` raw HCI, `ioctl SIOCGIWESSID`, `/dev/rfkill`, and `/var/run/wpa_supplicant/<iface>`.
- **AP Scanner, Signal Bars & Channel Scorer (`wifi scan`, `wifi best-channel`, `wifi audit`):** Visual 5-bar signal meter, 2.4 GHz / 5 GHz congestion scorer, and OPEN/WEP security audit.
- **Profiles, Hotspot & QR Sharing (`wifi connect`, `wifi up`, `wifi saved`, `wifi forget`, `wifi hotspot`, `wifi qr`, `wifi radio`):** Full connection lifecycle plus `WIFI:T:...;S:...;P:...;;` QR payloads.
- **Diagnostics, Auto-Heal & Daemon (`wifi ip`, `wifi ping`, `wifi diag`, `wifi auto-heal`, `daemon`):** Single-shot diagnostics, weak-signal automatic reconnection, persistent `~/.config/cl-wireless/config.conf` (`config`), and `systemd` user service installation (`service install`).
- **Interactive Keyboard TUI (`tui`):** Raw-mode ANSI dashboard with Overview, Wi-Fi APs, and Bluetooth tabs.
- **Bluetooth & Multi-Link Guard (`bt status`, `bt scan`, `bt pair`, `bt connect`, `guard`, `--json`):** Adapter/device management, 0–100 health scoring, failover ranking, and `--json` output across commands.

---

## Build & Test

```bash
chmod +x build.sh tests/run_all.sh
./build.sh
bash tests/run_all.sh
```
