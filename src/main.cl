// cl-wireless v1.0.0 — Pure-Cluster Wi-Fi, Bluetooth & Link Guard CLI

import std.sys
import std.fs
import std.strings
import "wifi_core.cl"
import "bt_core.cl"
import "link_guard.cl"
import "netlink_native.cl"

extern fn getenv(name: string) -> ptr

const CL_WIRELESS_VERSION: string = "1.0.0"

fn _print_usage():
    put f"cl-wireless v{CL_WIRELESS_VERSION} — Pure-Cluster Wi-Fi, Bluetooth & Link Guard"
    put "Usage: cl-wireless <command> [args...] [--json]"
    put "  info                          Show live Wi-Fi & Bluetooth hardware summary"
    put "  wifi status [--json]          Show live /proc/net/wireless RSSI & traffic"
    put "  wifi watch [count] [ms]       Live RSSI + RX/TX throughput monitor"
    put "  wifi scan [--rescan] [--json] Scan nearby Wi-Fi APs"
    put "  wifi best-channel [--json]    Analyze interference & pick cleanest 2.4/5GHz channels"
    put "  wifi connect <ssid> [pass]    Connect to a Wi-Fi network"
    put "  wifi disconnect <iface>       Disconnect a Wi-Fi interface"
    put "  wifi saved                    List saved Wi-Fi connection profiles"
    put "  wifi up|forget <profile>      Activate or delete a saved Wi-Fi profile"
    put "  wifi radio <on|off>           Enable or disable Wi-Fi radio"
    put "  wifi ip [iface]               Show IPv4 address, gateway, and DNS servers"
    put "  wifi ping [host]              Probe gateway/host RTT & packet loss"
    put "  wifi auto-heal <min> <prof>   Auto-reconnect profile if score < min"
    put "  wifi diag                     Full single-shot Wi-Fi/IP/RFKill/Ping check"
    put "  wifi hw-info [iface]          Native sysfs MTU, carrier, MAC & operstate"
    put "  wifi audit                    Band breakdown & OPEN/WEP security audit"
    put "  wifi dns-check [domain]       Verify live DNS resolution"
    put "  wifi set-dns <prof> <dns>     Set custom IPv4 DNS on a Wi-Fi profile"
    put "  wifi export                   Export Wi-Fi hardware & saved profiles summary"
    put "  wifi qr <ssid> [pass] [sec]   Generate standard WIFI QR share payload"
    put "  wifi hotspot <ssid> <pass>    Create a Wi-Fi hotspot"
    put "  rfkill [block|unblock <id>]   Show or toggle radio state via /dev/rfkill"
    put "  bt status [--json]            Show Bluetooth adapters & known devices"
    put "  bt scan [seconds]             Discover nearby Bluetooth devices"
    put "  bt info|gatt|remove <mac>     Inspect info/GATT or remove a device"
    put "  bt pair|trust|untrust <mac>   Pair or trust/untrust a Bluetooth device"
    put "  bt connect|disconnect <mac>   Connect or disconnect a Bluetooth device"
    put "  bt power|discoverable|pairable <on|off>  Toggle controller modes"
    put "  guard [--json]                Show Multi-Link Guard & failover ranking"
    put "  kernel-probe [--json]         Direct kernel AF_NETLINK, wpa_supplicant & BT HCI probe"
    put "  config show|set <min> <p> [ms] Persistent guard config (~/.config/cl-wireless)"
    put "  service print|install         Generate/install systemd user guard service"
    put "  daemon [ticks] [ms] [min] [p] Persistent auto-heal & telemetry daemon loop"
    put "  tui [ticks] [ms]              Interactive keyboard TUI (or scripted with ticks)"
    put "  --self-test                   Run internal parser & scoring verification"

fn _cfg_home() -> string:
    p := getenv("HOME")
    if ptr_to_int(p) == 0:
        return "/tmp"
    s := cstr_to_str(p)
    return s if len(s) > 0 else "/tmp"

fn _cfg_dir() -> string:
    return f"{_cfg_home()}/.config/cl-wireless"

fn _cfg_path() -> string:
    return f"{_cfg_dir()}/config.conf"

fn _cfg_load() -> (int, string, int):
    mut min_sc := 25
    mut prof := ""
    mut ms := 500
    p := _cfg_path()
    if path_exists(p) == 0:
        return (min_sc, prof, ms)
    txt := read_text(p)
    lines := str_split(txt, "\n")
    mut i := 0
    while i < lines.len():
        ln := str_trim(lines[i])
        if len(ln) > 0 and not str_starts_with(ln, "#"):
            kv := str_split(ln, "=")
            if kv.len() >= 2:
                k := str_trim(kv[0])
                v := str_trim(kv[1])
                if k == "min_score":
                    min_sc = to_int(v)
                elif k == "profile":
                    prof = v
                elif k == "interval_ms":
                    ms = to_int(v)
        i += 1
    if ms < 50: ms = 50
    return (min_sc, prof, ms)

fn _cfg_save(min_sc: int, prof: string, ms: int) -> int:
    _d := ensure_dir(_cfg_dir())
    body := f"# cl-wireless persistent configuration\nmin_score={min_sc}\nprofile={prof}\ninterval_ms={ms}\n"
    return write_text(_cfg_path(), body)

fn _run_self_test() -> int:
    sample_nmcli := "*:Home5G:AA\\:BB\\:CC\\:11\\:22\\:33:36:433 Mbit/s:82:WPA2\n :Neighbor24:11\\:22\\:33\\:44\\:55\\:66:6:130 Mbit/s:75:WPA2\n :CafeGuest:22\\:33\\:44\\:55\\:66\\:77:1:54 Mbit/s:40:\n"
    aps := wifi_parse_nmcli_output(sample_nmcli)
    if aps.len() != 3:
        put f"FAIL: expected 3 APs, got {aps.len()}"
        return 1
    if not aps[0].in_use or aps[0].ssid != "Home5G" or aps[0].channel != 36:
        put "FAIL: AP[0] parse mismatch"
        return 1
    if aps[2].security != "OPEN":
        put "FAIL: AP[2] open security mismatch"
        return 1

    b24, b5, rec := wifi_best_channels(aps)
    if b24 != 11:
        put f"FAIL: expected cleanest 2.4GHz ch 11, got {b24}"
        return 1
    if b5 != 36 and b5 != 48 and b5 != 149 and b5 != 40 and b5 != 44:
        put f"FAIL: unexpected 5GHz ch {b5}"
        return 1

    test_link := WifiLink("wlan0", "up", "00:11:22:33:44:55", 68, -42, -95, 2, 0, 1024, 512)
    sc, gr := link_score_wifi(test_link)
    if sc < 85 or gr != "EXCELLENT":
        put f"FAIL: link_score_wifi got {sc} {gr}"
        return 1

    bt_raw := "Device AA:BB:CC:DD:EE:FF Pixel Buds\nDevice 11:22:33:44:55:66 Keyboard\n"
    bdevs := bt_parse_devices(bt_raw)
    if bdevs.len() != 2 or bdevs[0].name != "Pixel Buds":
        put "FAIL: bt_parse_devices mismatch"
        return 1

    qr := wifi_qr_payload("ClusterNet", "pass1234", "WPA")
    if qr != "WIFI:T:WPA;S:ClusterNet;P:pass1234;;":
        put f"FAIL: qr payload mismatch: {qr}"
        return 1

    if bt_score_rssi(-50) != "EXCELLENT" or bt_score_rssi(-75) != "FAIR":
        put "FAIL: bt_score_rssi mismatch"
        return 1

    put f"cl-wireless self-test OK! (2.4GHz best={b24}, 5GHz best={b5}, score={sc}/100 {gr})"
    put f"  {rec}"
    return 0

extern fn usleep(usec: int) -> int

fn _has_flag(argc: int, flag: string) -> bool:
    mut i := 0
    while i < argc:
        if sys_arg(i) == flag:
            return true
        i += 1
    return false

fn main() -> int:
    argc := sys_argc()
    if argc < 1 or sys_arg(0) == "--help" or sys_arg(0) == "-h":
        _print_usage()
        return 0
    cmd := sys_arg(0)
    as_json := _has_flag(argc, "--json")
    if cmd == "--version":
        put f"cl-wireless {CL_WIRELESS_VERSION}"
        return 0
    if cmd == "--self-test":
        return _run_self_test()

    if cmd == "kernel-probe":
        nl_id := nl_genl_get_family_id("nl80211")
        bt_ok := nl_bt_hci_probe()
        nli := nl_wifi_iface_info()
        links := wifi_read_links()
        mut essid := nli.ssid
        mut iface_n := nli.ifname
        if len(iface_n) == 0 and links.len() > 0:
            iface_n = links[0].iface
        if len(essid) == 0 and len(iface_n) > 0:
            essid = nl_wifi_essid_ioctl(iface_n)
        mut wpa_ok := false
        if len(iface_n) > 0:
            wrc, _wout := wpa_ctrl_cmd(iface_n, "PING")
            if wrc == 0:
                wpa_ok = true
        if as_json:
            lb := "{"
            rb := "}"
            bt_s := "true" if bt_ok else "false"
            wpa_s := "true" if wpa_ok else "false"
            put f"{lb}\"nl80211_family_id\":{nl_id},\"nl80211_iface\":\"{nli.ifname}\",\"nl80211_freq_mhz\":{nli.freq_mhz},\"nl80211_tx_power_mbm\":{nli.tx_power_mbm},\"wpa_ctrl_socket\":{wpa_s},\"af_bluetooth_hci\":{bt_s},\"ioctl_essid\":\"{essid}\"{rb}"
            return 0
        put f"Kernel AF_NETLINK nl80211 family_id = {nl_id}"
        put f"Kernel nl80211 iface / freq / txpwr = {nli.ifname} (idx={nli.ifindex}) {nli.freq_mhz} MHz {nli.tx_power_mbm} mBm"
        put f"Direct wpa_supplicant UNIX socket   = {wpa_ok}"
        put f"Kernel AF_BLUETOOTH HCI raw socket  = {bt_ok}"
        put f"Kernel ioctl SIOCGIWESSID           = '{essid}'"
        return 0

    if cmd == "config":
        sub := sys_arg(1) if argc >= 2 else "show"
        if sub == "set":
            if argc < 4:
                put "Usage: cl-wireless config set <min_score> <profile> [interval_ms]"
                return 1
            c_min := to_int(sys_arg(2))
            c_prof := sys_arg(3)
            c_ms := to_int(sys_arg(4)) if argc >= 5 else 500
            _w := _cfg_save(c_min, c_prof, c_ms)
            put f"Saved config to {_cfg_path()} (min_score={c_min}, profile={c_prof}, interval_ms={c_ms})"
            return 0
        c_min, c_prof, c_ms := _cfg_load()
        put f"Config path : {_cfg_path()}"
        put f"min_score   : {c_min}"
        put f"profile     : {c_prof}"
        put f"interval_ms : {c_ms}"
        return 0

    if cmd == "service":
        sub := sys_arg(1) if argc >= 2 else "print"
        bin_p := real_path(sys_arg(0))
        unit := f"[Unit]\nDescription=cl-wireless Multi-Link Auto-Heal Daemon\nAfter=network-online.target\n\n[Service]\nType=simple\nExecStart={bin_p} daemon 0\nRestart=on-failure\nRestartSec=5\n\n[Install]\nWantedBy=default.target\n"
        if sub == "install":
            sdir := f"{_cfg_home()}/.config/systemd/user"
            _d := ensure_dir(sdir)
            spath := f"{sdir}/cl-wireless-guard.service"
            _w := write_text(spath, unit)
            put f"Installed systemd user unit: {spath}"
            put "Enable with: systemctl --user daemon-reload && systemctl --user enable --now cl-wireless-guard"
            return 0
        put unit
        return 0

    if cmd == "daemon":
        cfg_min, cfg_prof, cfg_ms := _cfg_load()
        ticks := to_int(sys_arg(1)) if argc >= 2 else 3
        mut ms := to_int(sys_arg(2)) if argc >= 3 else cfg_ms
        min_sc := to_int(sys_arg(3)) if argc >= 4 else cfg_min
        prof := sys_arg(4) if argc >= 5 else cfg_prof
        if ms < 50: ms = 50
        forever := (ticks == 0)
        mut t := 0
        while forever or t < ticks:
            links := wifi_read_links()
            if links.len() > 0:
                w := links[0]
                sc, gr := link_score_wifi(w)
                lbl := f"{t + 1}/inf" if forever else f"{t + 1}/{ticks}"
                put f"[daemon {lbl}] {w.iface} score={sc}({gr}) rssi={w.rssi_dbm}dBm qual={w.quality}/70"
                if sc < min_sc and len(prof) > 0:
                    put f"  [daemon] score < {min_sc}, triggering wifi_up('{prof}')..."
                    _rc, _m := wifi_up(prof)
            else:
                put f"[daemon {t + 1}] no active wifi interface"
            t += 1
            if forever or t < ticks:
                _u := usleep(ms * 1000)
        return 0

    if cmd == "tui":
        nl_id := nl_genl_get_family_id("nl80211")
        if argc >= 2:
            mut ticks := to_int(sys_arg(1))
            mut ms := to_int(sys_arg(2)) if argc >= 3 else 400
            if ticks < 1: ticks = 1
            if ms < 50: ms = 50
            aps := wifi_scan(false)
            b24, b5, _rec := wifi_best_channels(aps)
            mut t := 0
            while t < ticks:
                links := wifi_read_links()
                rfs := rfkill_read_all()
                put "\x1b[2J\x1b[H=== cl-wireless Live TUI Dashboard ==="
                put f"Kernel: nl80211_id={nl_id} | rfkill_devs={rfs.len()} | Cleanest: 2.4GHz=Ch{b24} 5GHz=Ch{b5}"
                if links.len() > 0:
                    w := links[0]
                    sc, gr := link_score_wifi(w)
                    bars := wifi_signal_bars(sc)
                    put f"Link  : [{w.iface}] {bars} {sc}/100 ({gr}) rssi={w.rssi_dbm}dBm qual={w.quality}/70 rx={w.rx_bytes} tx={w.tx_bytes}"
                put "--- Nearby Access Points ---"
                mut ai := 0
                while ai < aps.len() and ai < 6:
                    ap := aps[ai]
                    mk := "*" if ap.in_use else " "
                    put f" {mk} {wifi_signal_bars(ap.signal)} {ap.ssid} (ch={ap.channel}, {ap.signal}%, {ap.security})"
                    ai += 1
                t += 1
                if t < ticks:
                    _u := usleep(ms * 1000)
            return 0

        // Interactive keyboard-driven TUI (termios raw mode + poll)
        saved_term := tui_term_save()
        tui_term_set_raw(saved_term)
        mut aps := wifi_scan(false)
        mut tab := 1
        mut sel := 0
        mut running := true
        mut status_msg := "Keys: [1]Overview [2]Wi-Fi [3]BT [Up/Down]Select [s]Rescan [g]Guard [q]Quit"
        while running:
            links := wifi_read_links()
            rfs := rfkill_read_all()
            b24, b5, _rec := wifi_best_channels(aps)
            put "\x1b[2J\x1b[H=== cl-wireless Interactive TUI ==="
            put f"Tabs: [1]Overview  [2]Wi-Fi APs({aps.len()})  [3]Bluetooth | Kernel nl80211={nl_id} | Clean: 2.4G=Ch{b24} 5G=Ch{b5}"
            if tab == 1:
                if links.len() > 0:
                    w := links[0]
                    sc, gr := link_score_wifi(w)
                    put f"Wi-Fi : [{w.iface}] {wifi_signal_bars(sc)} {sc}/100 ({gr}) rssi={w.rssi_dbm}dBm qual={w.quality}/70"
                put f"RFKill: {rfs.len()} device(s) | Eth carrier: {eth_has_carrier()}"
            elif tab == 2:
                mut ai := 0
                while ai < aps.len() and ai < 10:
                    ap := aps[ai]
                    cur := ">" if ai == sel else " "
                    mk := "*" if ap.in_use else " "
                    put f"{cur}{mk} {wifi_signal_bars(ap.signal)} {ap.ssid} (ch={ap.channel}, {ap.signal}%, {ap.security})"
                    ai += 1
            elif tab == 3:
                bdevs := bt_list_devices()
                if bdevs.len() == 0:
                    put "Bluetooth: No adapters/devices found."
                else:
                    mut bi := 0
                    while bi < bdevs.len() and bi < 10:
                        d := bdevs[bi]
                        put f"  {d.mac} {d.name} connected={d.connected}"
                        bi += 1
            put f"\n{status_msg}"
            key := tui_poll_key(400)
            if key == 113 or key == 81 or key == 3: // q, Q, Ctrl-C
                running = false
            elif key == 49: // '1'
                tab = 1
            elif key == 50: // '2'
                tab = 2
            elif key == 51: // '3'
                tab = 3
            elif key == 1001 or key == 107: // Up or 'k'
                if sel > 0: sel -= 1
            elif key == 1002 or key == 106: // Down or 'j'
                if sel + 1 < aps.len(): sel += 1
            elif key == 115: // 's' rescan
                aps = wifi_scan(true)
                status_msg = f"Rescanned: {aps.len()} AP(s) found."
            elif key == 103: // 'g' guard check
                if links.len() > 0:
                    sc, gr := link_score_wifi(links[0])
                    status_msg = f"Guard: {links[0].iface} score={sc}/100 ({gr})"
            elif key == 114: // 'r'
                status_msg = "Refreshed telemetry."
        tui_term_restore(saved_term)
        put ""
        return 0

    if cmd == "rfkill":
        if argc >= 2:
            act := sys_arg(1)
            if act == "block" or act == "unblock":
                soft := 1 if act == "block" else 0
                mut idx := -1
                if argc >= 3 and sys_arg(2) != "all":
                    idx = to_int(sys_arg(2))
                rc := nl_rfkill_set(idx, soft)
                if rc == 0:
                    put f"rfkill {act} (idx={idx}) via /dev/rfkill OK"
                    return 0
                put f"rfkill {act} failed (rc={rc}, check /dev/rfkill permissions)"
                return 1
        rfs := rfkill_read_all()
        if rfs.len() == 0:
            put "No rfkill devices exposed in /sys/class/rfkill."
            return 0
        mut i := 0
        while i < rfs.len():
            r := rfs[i]
            put f"[{r.idx}] {r.name} ({r.kind}) soft_blocked={r.soft_blocked} hard_blocked={r.hard_blocked}"
            i += 1
        return 0

    if cmd == "info" or cmd == "guard":
        links := wifi_read_links()
        adapters := bt_read_adapters()
        bdevs := bt_list_devices()
        eth_up := eth_has_carrier()
        if as_json:
            mut w_sc := 0
            mut w_gr := "DOWN"
            mut w_if := ""
            if links.len() > 0:
                w_if = links[0].iface
                sc0, gr0 := link_score_wifi(links[0])
                w_sc = sc0
                w_gr = gr0
            lb := "{"
            rb := "}"
            put f"{lb}\"eth_up\":{eth_up},\"wifi_iface\":\"{w_if}\",\"wifi_score\":{w_sc},\"wifi_grade\":\"{w_gr}\",\"bt_adapters\":{adapters.len()},\"bt_devices\":{bdevs.len()}{rb}"
            return 0
        if cmd == "info":
            put f"cl-wireless v{CL_WIRELESS_VERSION} | Wi-Fi ifaces={links.len()} | BT adapters={adapters.len()}"
        link_print_guard_report(links, eth_up, bdevs)
        return 0

    if cmd == "wifi":
        sub := sys_arg(1) if argc >= 2 else "status"
        if sub == "status":
            links := wifi_read_links()
            if as_json:
                if links.len() == 0:
                    put "[]"
                    return 0
                w0 := links[0]
                sc0, gr0 := link_score_wifi(w0)
                lb := "{"
                rb := "}"
                put f"[{lb}\"iface\":\"{w0.iface}\",\"state\":\"{w0.operstate}\",\"mac\":\"{w0.mac}\",\"score\":{sc0},\"grade\":\"{gr0}\",\"rssi_dbm\":{w0.rssi_dbm},\"quality\":{w0.quality},\"rx_bytes\":{w0.rx_bytes},\"tx_bytes\":{w0.tx_bytes}{rb}]"
                return 0
            if links.len() == 0:
                put "No active Wi-Fi interfaces found in /proc/net/wireless."
                return 0
            mut i := 0
            while i < links.len():
                w := links[i]
                sc, gr := link_score_wifi(w)
                put f"[{w.iface}] state={w.operstate} mac={w.mac} score={sc}/100 ({gr}) rssi={w.rssi_dbm}dBm qual={w.quality}/70 rx={w.rx_bytes} tx={w.tx_bytes}"
                i += 1
            return 0
        elif sub == "watch":
            mut cnt := to_int(sys_arg(2)) if argc >= 3 else 5
            mut ms := to_int(sys_arg(3)) if argc >= 4 else 500
            if cnt < 1: cnt = 1
            if ms < 50: ms = 50
            mut prev_rx := 0
            mut prev_tx := 0
            mut prev_ns := sys_monotonic_ns()
            mut k := 0
            while k < cnt:
                links := wifi_read_links()
                now_ns := sys_monotonic_ns()
                if links.len() > 0:
                    w := links[0]
                    sc, gr := link_score_wifi(w)
                    mut rx_kbs := 0
                    mut tx_kbs := 0
                    dt_ms := (now_ns - prev_ns) / 1000000
                    if k > 0 and dt_ms > 0:
                        rx_kbs = ((w.rx_bytes - prev_rx) * 1000) / (dt_ms * 1024)
                        tx_kbs = ((w.tx_bytes - prev_tx) * 1000) / (dt_ms * 1024)
                    put f"[{k + 1}/{cnt}] {w.iface} rssi={w.rssi_dbm}dBm qual={w.quality}/70 score={sc}({gr}) rx={rx_kbs}KB/s tx={tx_kbs}KB/s"
                    prev_rx = w.rx_bytes
                    prev_tx = w.tx_bytes
                    prev_ns = now_ns
                k += 1
                if k < cnt:
                    _u := usleep(ms * 1000)
            return 0
        elif sub == "scan" or sub == "best-channel":
            do_rescan := _has_flag(argc, "--rescan")
            aps := wifi_scan(do_rescan)
            if sub == "best-channel":
                b24, b5, rec := wifi_best_channels(aps)
                if as_json:
                    lb := "{"
                    rb := "}"
                    put f"{lb}\"ap_count\":{aps.len()},\"best_24ghz\":{b24},\"best_5ghz\":{b5},\"recommendation\":\"{rec}\"{rb}"
                    return 0
                put f"Scanned {aps.len()} AP(s). Cleanest 2.4GHz=Ch {b24}, 5GHz=Ch {b5}"
                put f"Recommendation: {rec}"
                return 0
            if as_json:
                lb := "{"
                rb := "}"
                mut out_j := "["
                mut j := 0
                while j < aps.len():
                    ap := aps[j]
                    if j > 0:
                        out_j = out_j + ","
                    u_s := "true" if ap.in_use else "false"
                    out_j = out_j + f"{lb}\"in_use\":{u_s},\"ssid\":\"{ap.ssid}\",\"channel\":{ap.channel},\"signal\":{ap.signal},\"rate\":\"{ap.rate}\",\"security\":\"{ap.security}\",\"bssid\":\"{ap.bssid}\"{rb}"
                    j += 1
                put out_j + "]"
                return 0
            mut i := 0
            while i < aps.len():
                ap := aps[i]
                mark := "*" if ap.in_use else " "
                bars := wifi_signal_bars(ap.signal)
                put f" {mark} {bars} {ap.ssid} | ch={ap.channel} sig={ap.signal}% {ap.rate} | {ap.security} | {ap.bssid}"
                i += 1
            return 0
        elif sub == "saved":
            profs := wifi_saved_profiles()
            mut i := 0
            while i < profs.len():
                put f"  {profs[i]}"
                i += 1
            return 0
        elif sub == "up":
            if argc < 3:
                put "Usage: cl-wireless wifi up <profile>"
                return 1
            rc, msg := wifi_up(sys_arg(2))
            put msg
            return rc
        elif sub == "radio":
            if argc < 3:
                put "Usage: cl-wireless wifi radio <on|off>"
                return 1
            rc, msg := wifi_radio(sys_arg(2) == "on")
            if len(msg) > 0:
                put msg
            return rc
        elif sub == "ip":
            mut ifn := sys_arg(2) if argc >= 3 else ""
            if len(ifn) == 0:
                links := wifi_read_links()
                if links.len() > 0:
                    ifn = links[0].iface
            if len(ifn) == 0:
                put "No active Wi-Fi interface found."
                return 1
            put wifi_ip_info(ifn)
            return 0
        elif sub == "ping":
            tgt := sys_arg(2) if argc >= 3 else "1.1.1.1"
            rc, out := wifi_ping(tgt)
            put out
            return rc
        elif sub == "qr":
            if argc < 3:
                put "Usage: cl-wireless wifi qr <ssid> [password] [WPA|WEP|nopass]"
                return 1
            pw := sys_arg(3) if argc >= 4 else ""
            sec := sys_arg(4) if argc >= 5 else "WPA"
            put wifi_qr_payload(sys_arg(2), pw, sec)
            return 0
        elif sub == "auto-heal":
            if argc < 4:
                put "Usage: cl-wireless wifi auto-heal <min_score> <profile>"
                return 1
            min_sc := to_int(sys_arg(2))
            prof := sys_arg(3)
            links := wifi_read_links()
            mut cur_sc := 0
            if links.len() > 0:
                sc0, _gr0 := link_score_wifi(links[0])
                cur_sc = sc0
            if cur_sc < min_sc:
                put f"Auto-heal triggered (score={cur_sc} < {min_sc}), activating '{prof}'..."
                rc, msg := wifi_up(prof)
                put msg
                return rc
            put f"Link healthy (score={cur_sc} >= {min_sc}), no action needed."
            return 0
        elif sub == "diag":
            put "=== cl-wireless Diagnostics ==="
            rfs := rfkill_read_all()
            mut ri := 0
            while ri < rfs.len():
                r := rfs[ri]
                put f"  RFKill[{r.idx}] {r.name} ({r.kind}): soft={r.soft_blocked} hard={r.hard_blocked}"
                ri += 1
            links := wifi_read_links()
            if links.len() > 0:
                w := links[0]
                sc, gr := link_score_wifi(w)
                put f"  Link[{w.iface}]: state={w.operstate} score={sc}/100 ({gr}) rssi={w.rssi_dbm}dBm"
                put f"  AP: {wifi_active_ap_summary()}"
                put f"  IP: {wifi_ip_info(w.iface)}"
            rc_p, pout := wifi_ping("1.1.1.1")
            put f"  Ping(1.1.1.1) rc={rc_p}:"
            put pout
            return 0
        elif sub == "hw-info":
            mut ifn := sys_arg(2) if argc >= 3 else ""
            if len(ifn) == 0:
                links := wifi_read_links()
                if links.len() > 0: ifn = links[0].iface
            if len(ifn) == 0:
                put "No active Wi-Fi interface found."
                return 1
            put wifi_hw_info(ifn)
            return 0
        elif sub == "audit" or sub == "band-stats":
            aps := wifi_scan(false)
            put wifi_band_audit_summary(aps)
            mut i := 0
            while i < aps.len():
                ap := aps[i]
                if ap.security == "OPEN" or str_contains(ap.security, "WEP") == 1:
                    put f"  [WARN] Unencrypted/WEP AP: {ap.ssid} ({ap.bssid}) ch={ap.channel} sec={ap.security}"
                i += 1
            return 0
        elif sub == "dns-check":
            dom := sys_arg(2) if argc >= 3 else "github.com"
            rc_d, dout := wifi_dns_check(dom)
            put f"DNS({dom}) rc={rc_d}: {dout}"
            return rc_d
        elif sub == "set-dns":
            if argc < 4:
                put "Usage: cl-wireless wifi set-dns <profile> <dns1,dns2>"
                return 1
            rc_sd, msg_sd := wifi_set_dns(sys_arg(2), sys_arg(3))
            if len(msg_sd) > 0: put msg_sd
            return rc_sd
        elif sub == "export":
            links := wifi_read_links()
            profs := wifi_saved_profiles()
            lb := "{"
            rb := "}"
            mut ifn := ""
            mut sc := 0
            if links.len() > 0:
                ifn = links[0].iface
                sc0, _gr0 := link_score_wifi(links[0])
                sc = sc0
            put f"{lb}\"iface\":\"{ifn}\",\"score\":{sc},\"saved_profiles\":{profs.len()},\"active_ap\":\"{wifi_active_ap_summary()}\"{rb}"
            return 0
        elif sub == "forget":
            if argc < 3:
                put "Usage: cl-wireless wifi forget <profile>"
                return 1
            rc, msg := wifi_forget(sys_arg(2))
            put msg
            return rc
        elif sub == "hotspot":
            if argc < 4:
                put "Usage: cl-wireless wifi hotspot <ssid> <password>"
                return 1
            rc, msg := wifi_hotspot(sys_arg(2), sys_arg(3))
            put msg
            return rc
        elif sub == "connect":
            if argc < 3:
                put "Usage: cl-wireless wifi connect <ssid> [password]"
                return 1
            pw := sys_arg(3) if argc >= 4 else ""
            rc, msg := wifi_connect(sys_arg(2), pw)
            put msg
            return rc
        elif sub == "disconnect":
            if argc < 3:
                put "Usage: cl-wireless wifi disconnect <iface>"
                return 1
            rc, msg := wifi_disconnect(sys_arg(2))
            put msg
            return rc

    if cmd == "bt":
        sub := sys_arg(1) if argc >= 2 else "status"
        if sub == "status":
            ads := bt_read_adapters()
            devs := bt_list_devices()
            if as_json:
                lb := "{"
                rb := "}"
                mut dj := "["
                mut j := 0
                while j < devs.len():
                    d := devs[j]
                    if j > 0:
                        dj = dj + ","
                    p_s := "true" if d.paired else "false"
                    c_s := "true" if d.connected else "false"
                    dj = dj + f"{lb}\"mac\":\"{d.mac}\",\"name\":\"{d.name}\",\"paired\":{p_s},\"connected\":{c_s},\"rssi\":{d.rssi}{rb}"
                    j += 1
                put f"{lb}\"adapters\":{ads.len()},\"devices\":{dj}]{rb}"
                return 0
            if ads.len() == 0:
                put "No Bluetooth controllers detected (check bluetoothd / hardware)."
            mut i := 0
            while i < ads.len():
                a := ads[i]
                put f"Adapter [{a.name}] mac={a.mac} powered={a.powered} discoverable={a.discoverable}"
                i += 1
            mut j := 0
            while j < devs.len():
                d := devs[j]
                bq := bt_score_rssi(d.rssi)
                put f"  Device {d.mac} | {d.name} | paired={d.paired} connected={d.connected} rssi={d.rssi} ({bq})"
                j += 1
            return 0
        elif sub == "info" and argc >= 3:
            rc, msg := bt_device_info(sys_arg(2))
            put msg
            return rc
        elif sub == "gatt" and argc >= 3:
            rc, msg := bt_gatt_attrs(sys_arg(2))
            put msg
            return rc
        elif sub == "remove" and argc >= 3:
            rc, msg := bt_remove(sys_arg(2))
            put msg
            return rc
        elif sub == "scan":
            sec := to_int(sys_arg(2)) if argc >= 3 else 5
            devs := bt_scan(sec)
            mut i := 0
            while i < devs.len():
                d := devs[i]
                put f"  Device {d.mac} | {d.name} | rssi={d.rssi}"
                i += 1
            return 0
        elif sub == "pair" and argc >= 3:
            rc, msg := bt_pair(sys_arg(2))
            put msg
            return rc
        elif sub == "trust" and argc >= 3:
            rc, msg := bt_trust(sys_arg(2), true)
            put msg
            return rc
        elif sub == "untrust" and argc >= 3:
            rc, msg := bt_trust(sys_arg(2), false)
            put msg
            return rc
        elif sub == "connect" and argc >= 3:
            rc, msg := bt_connect(sys_arg(2))
            put msg
            return rc
        elif sub == "disconnect" and argc >= 3:
            rc, msg := bt_disconnect(sys_arg(2))
            put msg
            return rc
        elif sub == "power" and argc >= 3:
            rc, msg := bt_power(sys_arg(2) == "on")
            put msg
            return rc
        elif sub == "discoverable" and argc >= 3:
            rc, msg := bt_discoverable(sys_arg(2) == "on")
            put msg
            return rc
        elif sub == "pairable" and argc >= 3:
            rc, msg := bt_pairable(sys_arg(2) == "on")
            put msg
            return rc

    _print_usage()
    return 1
