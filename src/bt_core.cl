// cl-wireless: Pure-Cluster Bluetooth Adapter & Device Manager

import std.sys
import std.strings
import "wifi_core.cl"

model BtAdapter:
    name: string
    mac: string
    powered: bool
    discoverable: bool

model BtDevice:
    mac: string
    name: string
    paired: bool
    connected: bool
    rssi: int

fn bt_has_controller() -> bool:
    rc_h, out := _wc_run_capture("ls /sys/class/bluetooth 2>/dev/null")
    return len(str_trim(out)) > 0

fn bt_read_adapters() -> vector[BtAdapter]:
    adapters: vector[BtAdapter] := []
    if not bt_has_controller():
        return adapters
    rc_a, out := _wc_run_capture("timeout 3 bluetoothctl show < /dev/null")
    if len(str_trim(out)) == 0:
        return adapters
    lines := str_split(out, "\n")
    mut cur_name := "hci0"
    mut cur_mac := "00:00:00:00:00:00"
    mut cur_pwr := false
    mut cur_disc := false
    mut has_one := false
    mut i := 0
    while i < lines.len():
        ln := str_trim(lines[i])
        if str_starts_with(ln, "Controller ") == 1:
            if has_one:
                adapters.push(BtAdapter(cur_name, cur_mac, cur_pwr, cur_disc))
            cols := _wc_split_ws(ln)
            if cols.len() >= 2:
                cur_mac = cols[1]
            cur_name = "hci0"
            cur_pwr = false
            cur_disc = false
            has_one = true
        elif str_starts_with(ln, "Name:") == 1:
            cur_name = str_trim(ln[5:len(ln)])
        elif str_starts_with(ln, "Powered:") == 1:
            cur_pwr = (str_trim(ln[8:len(ln)]) == "yes")
        elif str_starts_with(ln, "Discoverable:") == 1:
            cur_disc = (str_trim(ln[13:len(ln)]) == "yes")
        i += 1
    if has_one:
        adapters.push(BtAdapter(cur_name, cur_mac, cur_pwr, cur_disc))
    return adapters

fn bt_parse_devices(raw: string) -> vector[BtDevice]:
    devs: vector[BtDevice] := []
    lines := str_split(raw, "\n")
    mut i := 0
    while i < lines.len():
        ln := str_trim(lines[i])
        if str_starts_with(ln, "Device ") == 1:
            cols := _wc_split_ws(ln)
            if cols.len() >= 2:
                mac := cols[1]
                mut nm := ""
                mut j := 2
                while j < cols.len():
                    if len(nm) > 0:
                        nm = nm + " "
                    nm = nm + cols[j]
                    j += 1
                if len(nm) == 0:
                    nm = mac
                devs.push(BtDevice(mac, nm, false, false, 0))
        i += 1
    return devs

fn bt_enrich_device(&d: BtDevice):
    rc_i, info := _wc_run_capture(f"timeout 3 bluetoothctl info {d.mac} < /dev/null")
    lines := str_split(info, "\n")
    mut i := 0
    while i < lines.len():
        ln := str_trim(lines[i])
        if str_starts_with(ln, "Paired:") == 1:
            d.paired = (str_trim(ln[7:len(ln)]) == "yes")
        elif str_starts_with(ln, "Connected:") == 1:
            d.connected = (str_trim(ln[10:len(ln)]) == "yes")
        elif str_starts_with(ln, "RSSI:") == 1:
            d.rssi = _wc_parse_clean_int(str_trim(ln[5:len(ln)]))
        i += 1

fn bt_list_devices() -> vector[BtDevice]:
    if not bt_has_controller():
        empty_devs: vector[BtDevice] := []
        return empty_devs
    rc_d, out := _wc_run_capture("timeout 3 bluetoothctl devices < /dev/null")
    mut devs := bt_parse_devices(out)
    mut i := 0
    while i < devs.len():
        mut d := devs[i]
        bt_enrich_device(&d)
        devs[(i)] = d
        i += 1
    return devs

fn bt_scan(seconds: int) -> vector[BtDevice]:
    mut s := seconds
    if s < 1:
        s = 3
    if s > 30:
        s = 30
    _rc := sys_run(f"bluetoothctl --timeout {s} scan on >/dev/null 2>&1")
    return bt_list_devices()

fn bt_connect(mac: string) -> (int, string):
    rc, out := _wc_run_capture(f"bluetoothctl connect {mac}")
    return (rc, str_trim(out))

fn bt_disconnect(mac: string) -> (int, string):
    rc, out := _wc_run_capture(f"bluetoothctl disconnect {mac}")
    return (rc, str_trim(out))

fn bt_power(on: bool) -> (int, string):
    mode := "on" if on else "off"
    rc, out := _wc_run_capture(f"timeout 3 bluetoothctl power {mode} < /dev/null")
    return (rc, str_trim(out))

fn bt_pair(mac: string) -> (int, string):
    rc, out := _wc_run_capture(f"timeout 10 bluetoothctl pair {mac} < /dev/null")
    return (rc, str_trim(out))

fn bt_trust(mac: string, enable: bool) -> (int, string):
    op := "trust" if enable else "untrust"
    rc, out := _wc_run_capture(f"timeout 3 bluetoothctl {op} {mac} < /dev/null")
    return (rc, str_trim(out))

fn bt_device_info(mac: string) -> (int, string):
    rc, out := _wc_run_capture(f"timeout 3 bluetoothctl info {mac} < /dev/null")
    return (rc, str_trim(out))

fn bt_remove(mac: string) -> (int, string):
    rc, out := _wc_run_capture(f"timeout 3 bluetoothctl remove {mac} < /dev/null")
    return (rc, str_trim(out))

fn bt_discoverable(on: bool) -> (int, string):
    mode := "on" if on else "off"
    rc, out := _wc_run_capture(f"timeout 3 bluetoothctl discoverable {mode} < /dev/null")
    return (rc, str_trim(out))

fn bt_pairable(on: bool) -> (int, string):
    mode := "on" if on else "off"
    rc, out := _wc_run_capture(f"timeout 3 bluetoothctl pairable {mode} < /dev/null")
    return (rc, str_trim(out))

fn bt_score_rssi(rssi: int) -> string:
    if rssi == 0: return "UNKNOWN"
    if rssi >= -55: return "EXCELLENT"
    if rssi >= -70: return "GOOD"
    if rssi >= -85: return "FAIR"
    return "WEAK"

fn bt_gatt_attrs(mac: string) -> (int, string):
    rc, out := _wc_run_capture(f"timeout 4 bluetoothctl gatt.list-attributes {mac} < /dev/null")
    return (rc, str_trim(out))
