// cl-wireless: Upgraded Link Guard, Channel Congestion Analyzer & Multi-Link Ranking

import "wifi_core.cl"
import "bt_core.cl"

fn link_score_wifi(w: WifiLink) -> (int, string):
    if w.operstate != "up":
        return (0, "DOWN")
    // Combine link quality (max 70 -> 60 pts) and RSSI (-30..-90 dBm -> 40 pts) minus retry penalty
    mut q_pts := (w.quality * 60) / 70
    if q_pts > 60:
        q_pts = 60
    if q_pts < 0:
        q_pts = 0
    mut r_pts := 0
    if w.rssi_dbm >= -45:
        r_pts = 40
    elif w.rssi_dbm <= -90:
        r_pts = 0
    else:
        r_pts = ((w.rssi_dbm + 90) * 40) / 45
    mut score := q_pts + r_pts
    if w.retries > 50:
        score -= 10
    if score < 0:
        score = 0
    if score > 100:
        score = 100
    mut grade := "WEAK"
    if score >= 85:
        grade = "EXCELLENT"
    elif score >= 65:
        grade = "GOOD"
    elif score >= 40:
        grade = "FAIR"
    return (score, grade)

fn _lg_abs(x: int) -> int = -x if x < 0 else x

fn wifi_best_channels(aps: vector[WifiAP]) -> (int, int, string):
    // Score 2.4 GHz canonical non-overlapping channels: 1, 6, 11
    c24 := [1, 6, 11]
    mut best24 := 1
    mut best24_load := 1000000000
    mut ci := 0
    while ci < c24.len():
        cand := c24[ci]
        mut load := 0
        mut ai := 0
        while ai < aps.len():
            ap := aps[ai]
            if ap.channel >= 1 and ap.channel <= 14 and not ap.in_use:
                dist := _lg_abs(ap.channel - cand)
                if dist < 5:
                    weight := (5 - dist) * (ap.signal + 10)
                    load += weight
            ai += 1
        if load < best24_load:
            best24_load = load
            best24 = cand
        ci += 1

    // Score common 5 GHz channels: 36, 40, 44, 48, 149, 153, 157, 161
    c5 := [36, 40, 44, 48, 149, 153, 157, 161]
    mut best5 := 36
    mut best5_load := 1000000000
    ci = 0
    while ci < c5.len():
        cand := c5[ci]
        mut load := 0
        mut ai := 0
        while ai < aps.len():
            ap := aps[ai]
            if ap.channel >= 36 and not ap.in_use:
                if ap.channel == cand:
                    load += (ap.signal + 10) * 4
                elif _lg_abs(ap.channel - cand) <= 4:
                    load += ap.signal + 10
            ai += 1
        if load < best5_load:
            best5_load = load
            best5 = cand
        ci += 1

    rec := f"Prefer 5GHz Ch {best5} (load={best5_load}) or 2.4GHz Ch {best24} (load={best24_load})"
    return (best24, best5, rec)

fn link_print_guard_report(links: vector[WifiLink], eth_up: bool, bt_devs: vector[BtDevice]):
    put "=== cl-wireless Multi-Link Guard Report ==="
    eth_str := "UP (Priority 1 - Primary)" if eth_up else "DOWN"
    put f"  Ethernet Carrier : {eth_str}"
    mut i := 0
    while i < links.len():
        w := links[i]
        sc, gr := link_score_wifi(w)
        prio := "Primary" if not eth_up else "Hot-Failover"
        put f"  Wi-Fi [{w.iface}] ({prio}) : state={w.operstate} score={sc}/100 ({gr}) rssi={w.rssi_dbm}dBm qual={w.quality}/70"
        i += 1
    mut bt_conn := 0
    i = 0
    while i < bt_devs.len():
        if bt_devs[i].connected:
            bt_conn += 1
        i += 1
    put f"  Bluetooth Devices: {bt_devs.len()} known, {bt_conn} connected"
