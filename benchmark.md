# `cl-wireless` (`cluster-wifi`) Benchmark & Feature Comparison

Verified on **Linux (`x86_64`)** with live Wi-Fi interface **`wlx002df45b5e51`** (`cl-wireless 1.0.0`, **`93 KB`** native binary compiled via `cl --clil -O3`, zero external runtime libraries).

---

## 1. Real Measured Latency vs Existing Tools

| Operation / Tool | Avg Latency | Speedup / Notes |
| :--- | :---: | :--- |
| **`cl-wireless wifi status`** *(pure-Cluster `/proc/net/wireless` + `sysfs`)* | **`0.60 ms`** *(30 runs)* | **15.9× faster** than `nmcli dev show`, **40.5× faster** than Python+`nmcli` |
| **`cl-wireless --self-test`** *(AP parser + channel scoring + BT parser)* | **`0.45 ms`** *(30 runs)* | Sub-millisecond cold start & channel scoring |
| **`nmcli -t dev show wlx002df45b5e51`** *(C + `libnm` + D-Bus IPC)* | `9.54 ms` *(30 runs)* | Baseline NetworkManager device query |
| **`python3` subprocess + `nmcli`** *(typical script wrapper)* | `24.27 ms` *(15 runs)* | Python VM startup + D-Bus overhead |
| **`nmcli -t dev wifi list`** *(raw AP list)* | `11.15–17.99 ms` *(10 runs)* | NetworkManager cached AP list |
| **`cl-wireless wifi best-channel`** *(spawns `nmcli` + channel scoring)* | `494.29 ms` *(10 runs)* | `< 0.5 ms` in-process parsing/scoring; remainder is `nmcli` subshell |

---

## 2. Direct Feature Comparison

| Feature | `cl-wireless` | `nmcli` | `iwconfig` | `bluetoothctl` |
| :--- | :---: | :---: | :---: | :---: |
| **Zero-Subprocess `/proc/net/wireless` + `sysfs` Telemetry (`0.60 ms`)** | ✅ | ❌ (D-Bus) | ✅ | ❌ |
| **Real-Time RSSI & RX/TX KB/s Throughput Monitor (`wifi watch`)** | ✅ | ❌ | ❌ | ❌ |
| **2.4 GHz & 5 GHz Interference Channel Scorer (`wifi best-channel`)** | ✅ | ❌ | ❌ | ❌ |
| **Unified Wi-Fi + Ethernet + Bluetooth Multi-Link Guard (`guard`)** | ✅ | ⚠️ (partial) | ❌ | ❌ |
| **Wi-Fi Connect, Hotspot, Saved Profiles & Forget** | ✅ | ✅ | ❌ | ❌ |
| **Bluetooth Adapter/Device Status, Scan, Pair, Trust & Connect** | ✅ | ❌ | ❌ | ✅ |
| **Machine-Readable `--json` Output** | ✅ | ❌ | ❌ | ❌ |
| **Standalone Native Binary Size** | **`93 KB`** | `libnm` + D-Bus | legacy WEXT | `bluez` client |
