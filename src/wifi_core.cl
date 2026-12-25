// cl-wireless: Pure-Cluster Wi-Fi Telemetry, Scanner & Connection Manager

import std.sys
import std.strings

model WifiLink:
    iface: string
    operstate: string
    mac: string
    quality: int
    rssi_dbm: int
    noise_dbm: int
    retries: int
    misc_err: int
    rx_bytes: int
    tx_bytes: int

model WifiAP:
    in_use: bool
    ssid: string
    bssid: string
    channel: int
    rate: string
    signal: int
    security: string

model RfkillState:
    idx: int
    name: string
    kind: string
    soft_blocked: bool
    hard_blocked: bool

fn _wc_run_capture(cmd: string) -> (int, string):
    tmp_p := "/tmp/.cl_wifi_cmd.out"
    rc := sys_run(f"{cmd} > {tmp_p} 2>/dev/null")
    out := ""
    if file_exists(tmp_p):
        out = file_read(tmp_p)
        sys_run(f"rm -f {tmp_p}")
    return (rc, out)

fn _wc_parse_clean_int(raw: string) -> int:
    t := str_trim(raw)
    if str_ends_with(t, ".") == 1:
        t = t[0:(len(t) - 1)]
    if len(t) == 0:
        return 0
    return to_int(t)

fn _wc_split_ws(line: string) -> vector[string]:
    parts: vector[string] := []
    n := len(line)
    mut i := 0
    while i < n:
        while i < n and (byte_at(line, i) == 32 or byte_at(line, i) == 9):
            i += 1
        start := i
        while i < n and byte_at(line, i) != 32 and byte_at(line, i) != 9:
            i += 1
        if i > start:
            parts.push(line[start:i])
    return parts

fn _wc_split_unescaped_colon(line: string) -> vector[string]:
    parts: vector[string] := []
    n := len(line)
    mut start := 0
    mut has_esc := false
    mut cur := ""
    mut i := 0
    while i < n:
        b := byte_at(line, i)
        if b == 92 and (i + 1) < n:
            if not has_esc:
                cur = line[start:i]
                has_esc = true
            else:
                cur = cur + line[start:i]
            cur = cur + line[(i + 1):(i + 2)]
            i += 2
            start = i
        elif b == 58:
            if has_esc:
                parts.push(cur + line[start:i])
                cur = ""
                has_esc = false
            else:
                parts.push(line[start:i])
            i += 1
            start = i
        else:
            i += 1
    if has_esc:
        parts.push(cur + line[start:n])
    else:
        parts.push(line[start:n])
    return parts

fn _wc_read_sysfs_line(path: string, fallback: string) -> string:
    if not file_exists(path):
        return fallback
    return str_trim(file_read(path))

fn wifi_read_links() -> vector[WifiLink]:
    links: vector[WifiLink] := []
    if not file_exists("/proc/net/wireless"):
        return links
    raw := file_read("/proc/net/wireless")
    lines := str_split(raw, "\n")
    mut li := 2
    while li < lines.len():
        ln := str_trim(lines[li])
        if len(ln) > 0:
            cols := _wc_split_ws(ln)
            if cols.len() >= 10:
                mut ifn := cols[0]
                if str_ends_with(ifn, ":") == 1:
                    ifn = ifn[0:(len(ifn) - 1)]
                op := _wc_read_sysfs_line(f"/sys/class/net/{ifn}/operstate", "unknown")
                mac := _wc_read_sysfs_line(f"/sys/class/net/{ifn}/address", "00:00:00:00:00:00")
                rx_b := _wc_parse_clean_int(_wc_read_sysfs_line(f"/sys/class/net/{ifn}/statistics/rx_bytes", "0"))
                tx_b := _wc_parse_clean_int(_wc_read_sysfs_line(f"/sys/class/net/{ifn}/statistics/tx_bytes", "0"))
                qual := _wc_parse_clean_int(cols[2])
                rssi := _wc_parse_clean_int(cols[3])
                noise := _wc_parse_clean_int(cols[4])
                ret_c := _wc_parse_clean_int(cols[8])
                misc_c := _wc_parse_clean_int(cols[9])
                links.push(WifiLink(ifn, op, mac, qual, rssi, noise, ret_c, misc_c, rx_b, tx_b))
        li += 1
    return links

fn eth_has_carrier() -> bool:
    rc_e, out := _wc_run_capture("ls /sys/class/net")
    ifaces := str_split(str_trim(out), "\n")
    mut i := 0
    while i < ifaces.len():
        ifn := str_trim(ifaces[i])
        if len(ifn) > 0 and ifn != "lo" and not file_exists(f"/sys/class/net/{ifn}/wireless"):
            op := _wc_read_sysfs_line(f"/sys/class/net/{ifn}/operstate", "down")
            if op == "up":
                return true
        i += 1
    return false

fn wifi_parse_nmcli_output(raw: string) -> vector[WifiAP]:
    aps: vector[WifiAP] := []
    lines := str_split(raw, "\n")
    mut i := 0
    while i < lines.len():
        ln := str_trim(lines[i])
        if len(ln) > 0:
            f := _wc_split_unescaped_colon(ln)
            if f.len() >= 7:
                used := (str_trim(f[0]) == "*")
                mut ssid := f[1]
                if len(ssid) == 0:
                    ssid = "<hidden>"
                bssid := f[2]
                ch := _wc_parse_clean_int(f[3])
                rate := f[4]
                sig := _wc_parse_clean_int(f[5])
                mut sec := f[6]
                if len(sec) == 0:
                    sec = "OPEN"
                aps.push(WifiAP(used, ssid, bssid, ch, rate, sig, sec))
        i += 1
    return aps

fn wifi_scan(rescan: bool) -> vector[WifiAP]:
    if rescan:
        _rc := sys_run("nmcli dev wifi rescan >/dev/null 2>&1")
    rc_s, out := _wc_run_capture("nmcli -t -f IN-USE,SSID,BSSID,CHAN,RATE,SIGNAL,SECURITY dev wifi list")
    return wifi_parse_nmcli_output(out)

fn wifi_connect(ssid: string, password: string) -> (int, string):
    if len(password) == 0:
        rc, out := _wc_run_capture(f"nmcli dev wifi connect \"{ssid}\"")
        return (rc, str_trim(out))
    rc, out := _wc_run_capture(f"nmcli dev wifi connect \"{ssid}\" password \"{password}\"")
    return (rc, str_trim(out))

fn wifi_disconnect(iface: string) -> (int, string):
    rc, out := _wc_run_capture(f"nmcli dev disconnect \"{iface}\"")
    return (rc, str_trim(out))

fn wifi_saved_profiles() -> vector[string]:
    rc_s, out := _wc_run_capture("nmcli -t -f NAME,TYPE,DEVICE con show")
    res: vector[string] := []
    lines := str_split(out, "\n")
    mut i := 0
    while i < lines.len():
        ln := str_trim(lines[i])
        if len(ln) > 0 and str_contains(ln, "802-11-wireless") == 1:
            res.push(ln)
        i += 1
    return res

fn wifi_forget(profile: string) -> (int, string):
    rc, out := _wc_run_capture(f"nmcli con delete \"{profile}\"")
    return (rc, str_trim(out))

fn wifi_hotspot(ssid: string, password: string) -> (int, string):
    rc, out := _wc_run_capture(f"nmcli dev wifi hotspot ssid \"{ssid}\" password \"{password}\"")
    return (rc, str_trim(out))

fn wifi_up(profile: string) -> (int, string):
    rc, out := _wc_run_capture(f"nmcli con up \"{profile}\"")
    return (rc, str_trim(out))

fn wifi_radio(on: bool) -> (int, string):
    mode := "on" if on else "off"
    rc, out := _wc_run_capture(f"nmcli radio wifi {mode}")
    return (rc, str_trim(out))

fn rfkill_read_all() -> vector[RfkillState]:
    states: vector[RfkillState] := []
    mut idx := 0
    while idx < 16:
        base := f"/sys/class/rfkill/rfkill{idx}"
        if file_exists(f"{base}/type"):
            nm := _wc_read_sysfs_line(f"{base}/name", f"rfkill{idx}")
            tp := _wc_read_sysfs_line(f"{base}/type", "unknown")
            sb := (_wc_parse_clean_int(_wc_read_sysfs_line(f"{base}/soft", "0")) != 0)
            hb := (_wc_parse_clean_int(_wc_read_sysfs_line(f"{base}/hard", "0")) != 0)
            states.push(RfkillState(idx, nm, tp, sb, hb))
        idx += 1
    return states

fn wifi_ip_info(iface: string) -> string:
    rc_i, out := _wc_run_capture(f"nmcli -t -f IP4.ADDRESS,IP4.GATEWAY,IP4.DNS dev show \"{iface}\"")
    return str_trim(out)

fn wifi_ping(target: string) -> (int, string):
    rc_p, out := _wc_run_capture(f"ping -c 2 -W 1 \"{target}\"")
    return (rc_p, str_trim(out))

fn wifi_qr_payload(ssid: string, password: string, sec: string) -> string:
    mut t := sec
    if len(password) == 0:
        t = "nopass"
    elif len(t) == 0:
        t = "WPA"
    return f"WIFI:T:{t};S:{ssid};P:{password};;"

fn wifi_signal_bars(sig: int) -> string:
    if sig >= 80: return "[#####]"
    if sig >= 60: return "[####-]"
    if sig >= 40: return "[###--]"
    if sig >= 20: return "[##---]"
    return "[#----]"

fn wifi_active_ap_summary() -> string:
    rc_a, out := _wc_run_capture("nmcli -t -f IN-USE,SSID,BSSID,CHAN,FREQ,RATE,SIGNAL,SECURITY dev wifi list")
    lines := str_split(out, "\n")
    mut i := 0
    while i < lines.len():
        ln := str_trim(lines[i])
        if str_starts_with(ln, "*:") == 1:
            f := _wc_split_unescaped_colon(ln)
            if f.len() >= 8:
                return f"ssid={f[1]} bssid={f[2]} ch={f[3]} freq={f[4]} rate={f[5]} sig={f[6]}% sec={f[7]}"
        i += 1
    return "no active Wi-Fi AP associated"

fn wifi_hw_info(iface: string) -> string:
    mtu := _wc_read_sysfs_line(f"/sys/class/net/{iface}/mtu", "0")
    mac := _wc_read_sysfs_line(f"/sys/class/net/{iface}/address", "00:00:00:00:00:00")
    carrier := _wc_read_sysfs_line(f"/sys/class/net/{iface}/carrier", "0")
    op := _wc_read_sysfs_line(f"/sys/class/net/{iface}/operstate", "unknown")
    return f"iface={iface} state={op} carrier={carrier} mtu={mtu} mac={mac}"

fn wifi_band_audit_summary(aps: vector[WifiAP]) -> string:
    mut c24 := 0
    mut c5 := 0
    mut open_n := 0
    mut hidden_n := 0
    mut wpa3_n := 0
    mut i := 0
    while i < aps.len():
        ap := aps[i]
        if ap.channel >= 1 and ap.channel <= 14: c24 += 1
        elif ap.channel >= 36: c5 += 1
        if ap.security == "OPEN" or str_contains(ap.security, "WEP") == 1: open_n += 1
        if ap.ssid == "<hidden>": hidden_n += 1
        if str_contains(ap.security, "WPA3") == 1: wpa3_n += 1
        i += 1
    return f"total={aps.len()} 2.4GHz={c24} 5GHz={c5} wpa3={wpa3_n} open_or_wep={open_n} hidden={hidden_n}"

fn wifi_dns_check(domain: string) -> (int, string):
    rc, out := _wc_run_capture(f"getent hosts \"{domain}\"")
    return (rc, str_trim(out))

fn wifi_set_dns(profile: string, dns_list: string) -> (int, string):
    rc, out := _wc_run_capture(f"nmcli con mod \"{profile}\" ipv4.dns \"{dns_list}\" ipv4.ignore-auto-dns yes")
    return (rc, str_trim(out))
