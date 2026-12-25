// cl-wireless: Direct Linux Kernel Socket Layer (AF_NETLINK nl80211, AF_INET WEXT ioctl, AF_BLUETOOTH HCI)
// Zero external dependencies — raw syscalls/C-ABI sockets directly from pure Cluster.

extern fn socket(domain: int, typ: int, protocol: int) -> int
extern fn bind(fd: int, addr: ptr, addrlen: int) -> int
extern fn connect(fd: int, addr: ptr, addrlen: int) -> int
extern fn send(fd: int, buf: ptr, len: int, flags: int) -> int
extern fn recv(fd: int, buf: ptr, len: int, flags: int) -> int
extern fn close(fd: int) -> int
extern fn ioctl(fd: int, req: int, arg: ptr) -> int
extern fn open(path: string, flags: int, mode: int) -> int
extern fn read(fd: int, buf: ptr, count: int) -> int
extern fn write(fd: int, buf: ptr, count: int) -> int
extern fn unlink(path: string) -> int
extern fn getpid() -> int
extern fn setsockopt(fd: int, level: int, optname: int, optval: ptr, optlen: int) -> int
extern fn poll(fds: ptr, nfds: int, timeout: int) -> int
extern fn tcgetattr(fd: int, termios_p: ptr) -> int
extern fn tcsetattr(fd: int, opt: int, termios_p: ptr) -> int

model NlIfaceInfo:
    ifname: string
    ifindex: int
    freq_mhz: int
    tx_power_mbm: int
    ssid: string

fn _nl_write_u16_le(p: ptr, off: int, v: int):
    ptr_write_u8(ptr_add(p, off), v & 255)
    ptr_write_u8(ptr_add(p, off + 1), (v >> 8) & 255)

fn _nl_read_u16_le(p: ptr, off: int) -> int:
    b0 := ptr_read_u8(ptr_add(p, off)) & 255
    b1 := ptr_read_u8(ptr_add(p, off + 1)) & 255
    return b0 | (b1 << 8)

fn _nl_read_u32_le(p: ptr, off: int) -> int:
    b0 := ptr_read_u8(ptr_add(p, off)) & 255
    b1 := ptr_read_u8(ptr_add(p, off + 1)) & 255
    b2 := ptr_read_u8(ptr_add(p, off + 2)) & 255
    b3 := ptr_read_u8(ptr_add(p, off + 3)) & 255
    return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)

fn _nl_zero(p: ptr, n: int):
    mut i := 0
    while i < n:
        ptr_write_u8(ptr_add(p, i), 0)
        i += 1

// Query Linux NETLINK_GENERIC (AF_NETLINK=16, SOCK_RAW=3, proto=16) for a kernel family ID (e.g. "nl80211")
fn nl_genl_get_family_id(family_name: string) -> int:
    fd := socket(16, 3, 16)
    if fd < 0:
        return -1

    sa := mem_alloc(12)
    _nl_zero(sa, 12)
    _nl_write_u16_le(sa, 0, 16) // AF_NETLINK
    if bind(fd, sa, 12) < 0:
        mem_free(sa)
        _c := close(fd)
        return -2

    name_len := len(family_name) + 1
    nla_len := 4 + name_len
    nla_aligned := (nla_len + 3) & (~3)
    total_len := 20 + nla_aligned

    msg := mem_alloc(total_len)
    _nl_zero(msg, total_len)
    // nlmsghdr (16 bytes)
    ptr_write_i32(msg, total_len)
    _nl_write_u16_le(msg, 4, 16) // GENL_ID_CTRL = 16
    _nl_write_u16_le(msg, 6, 1)  // NLM_F_REQUEST = 1
    ptr_write_i32(ptr_add(msg, 8), 1)
    // genlmsghdr (4 bytes)
    ptr_write_u8(ptr_add(msg, 16), 3) // CTRL_CMD_GETFAMILY = 3
    ptr_write_u8(ptr_add(msg, 17), 1) // version = 1
    // nlattr (CTRL_ATTR_FAMILY_NAME = 2)
    _nl_write_u16_le(msg, 20, nla_len)
    _nl_write_u16_le(msg, 22, 2)
    mut i := 0
    while i < len(family_name):
        ptr_write_u8(ptr_add(msg, 24 + i), byte_at(family_name, i) & 255)
        i += 1
    ptr_write_u8(ptr_add(msg, 24 + len(family_name)), 0)

    sent := send(fd, msg, total_len, 0)
    mem_free(msg)
    mem_free(sa)
    if sent < 0:
        _c := close(fd)
        return -3

    rbuf := mem_alloc(4096)
    _nl_zero(rbuf, 4096)
    n := recv(fd, rbuf, 4096, 0)
    _c := close(fd)
    if n < 20:
        mem_free(rbuf)
        return -4

    nl_type := _nl_read_u16_le(rbuf, 4)
    if nl_type == 2:
        mem_free(rbuf)
        return -5

    mut off := 20
    mut fam_id := -6
    while off + 4 <= n:
        alen := _nl_read_u16_le(rbuf, off)
        atype := _nl_read_u16_le(rbuf, off + 2) & 16383
        if alen < 4:
            off = n
        else:
            if atype == 1 and alen >= 6:
                fam_id = _nl_read_u16_le(rbuf, off + 4)
                off = n
            else:
                off = off + ((alen + 3) & (~3))
    mem_free(rbuf)
    return fam_id

// Probe Linux AF_BLUETOOTH (31) HCI raw socket directly in kernel
fn nl_bt_hci_probe() -> bool:
    fd := socket(31, 3, 1) // AF_BLUETOOTH=31, SOCK_RAW=3, BTPROTO_HCI=1
    if fd < 0:
        return false
    _c := close(fd)
    return true

// Query active ESSID directly from Linux kernel via AF_INET DGRAM ioctl SIOCGIWESSID (0x8B1B)
fn nl_wifi_essid_ioctl(iface: string) -> string:
    fd := socket(2, 2, 0) // AF_INET, SOCK_DGRAM
    if fd < 0:
        return ""
    iwreq := mem_alloc(40)
    essid := mem_alloc(36)
    _nl_zero(iwreq, 40)
    _nl_zero(essid, 36)
    mut i := 0
    while i < len(iface) and i < 15:
        ptr_write_u8(ptr_add(iwreq, i), byte_at(iface, i) & 255)
        i += 1
    // u.essid.pointer at offset 16 (8 bytes on x86_64), length (u16) at 24, flags (u16) at 26
    ptr_write(ptr_add(iwreq, 16), ptr_to_int(essid))
    _nl_write_u16_le(iwreq, 24, 32)
    _nl_write_u16_le(iwreq, 26, 0)
    rc := ioctl(fd, 35611, iwreq) // SIOCGIWESSID = 0x8B1B
    _c := close(fd)
    mut out := ""
    if rc == 0:
        mut elen := _nl_read_u16_le(iwreq, 24)
        if elen > 32: elen = 32
        if elen > 0:
            ptr_write_u8(ptr_add(essid, elen), 0)
            out = cstr_to_str(essid)
    mem_free(essid)
    mem_free(iwreq)
    return out

fn _nl_write_u32_le(p: ptr, off: int, v: int):
    ptr_write_u8(ptr_add(p, off), v & 255)
    ptr_write_u8(ptr_add(p, off + 1), (v >> 8) & 255)
    ptr_write_u8(ptr_add(p, off + 2), (v >> 16) & 255)
    ptr_write_u8(ptr_add(p, off + 3), (v >> 24) & 255)

fn _nl_copy_str(p: ptr, off: int, s: string, max_len: int):
    mut i := 0
    while i < len(s) and i < max_len:
        ptr_write_u8(ptr_add(p, off + i), byte_at(s, i) & 255)
        i += 1
    ptr_write_u8(ptr_add(p, off + i), 0)

// Query NL80211_CMD_GET_INTERFACE (cmd=5, NLM_F_DUMP) directly from AF_NETLINK
fn nl_wifi_iface_info() -> NlIfaceInfo:
    mut res := NlIfaceInfo(ifname: "", ifindex: 0, freq_mhz: 0, tx_power_mbm: 0, ssid: "")
    fam := nl_genl_get_family_id("nl80211")
    if fam <= 0:
        return res

    fd := socket(16, 3, 16)
    if fd < 0:
        return res
    sa := mem_alloc(12)
    _nl_zero(sa, 12)
    _nl_write_u16_le(sa, 0, 16)
    if bind(fd, sa, 12) < 0:
        mem_free(sa)
        _c := close(fd)
        return res

    req := mem_alloc(20)
    _nl_zero(req, 20)
    ptr_write_i32(req, 20)
    _nl_write_u16_le(req, 4, fam)
    _nl_write_u16_le(req, 6, 769) // NLM_F_REQUEST (0x1) | NLM_F_DUMP (0x300)
    ptr_write_i32(ptr_add(req, 8), 2)
    ptr_write_u8(ptr_add(req, 16), 5) // NL80211_CMD_GET_INTERFACE = 5
    ptr_write_u8(ptr_add(req, 17), 1)
    sent := send(fd, req, 20, 0)
    mem_free(req)
    mem_free(sa)
    if sent < 0:
        _c := close(fd)
        return res

    rbuf := mem_alloc(8192)
    _nl_zero(rbuf, 8192)
    n := recv(fd, rbuf, 8192, 0)
    _c := close(fd)
    if n < 20:
        mem_free(rbuf)
        return res

    nl_type := _nl_read_u16_le(rbuf, 4)
    if nl_type != fam:
        mem_free(rbuf)
        return res

    nl_len := _nl_read_u32_le(rbuf, 0)
    mut end_off := nl_len
    if end_off > n: end_off = n
    mut off := 20
    while off + 4 <= end_off:
        alen := _nl_read_u16_le(rbuf, off)
        atype := _nl_read_u16_le(rbuf, off + 2) & 16383
        if alen < 4:
            off = end_off
        else:
            if atype == 3 and alen >= 8: // NL80211_ATTR_IFINDEX
                res.ifindex = _nl_read_u32_le(rbuf, off + 4)
            elif atype == 4 and alen > 4: // NL80211_ATTR_IFNAME
                res.ifname = cstr_to_str(ptr_add(rbuf, off + 4))
            elif atype == 38 and alen >= 8: // NL80211_ATTR_WIPHY_FREQ
                res.freq_mhz = _nl_read_u32_le(rbuf, off + 4)
            elif atype == 46 and alen >= 8: // NL80211_ATTR_WIPHY_TX_POWER_LEVEL
                res.tx_power_mbm = _nl_read_u32_le(rbuf, off + 4)
            elif atype == 52 and alen > 4: // NL80211_ATTR_SSID
                slen := alen - 4
                sbuf := mem_alloc(slen + 1)
                mut k := 0
                while k < slen and k < 32:
                    ptr_write_u8(ptr_add(sbuf, k), ptr_read_u8(ptr_add(rbuf, off + 4 + k)))
                    k += 1
                ptr_write_u8(ptr_add(sbuf, k), 0)
                res.ssid = cstr_to_str(sbuf)
                mem_free(sbuf)
            off = off + ((alen + 3) & (~3))
    mem_free(rbuf)
    return res

// Direct kernel /dev/rfkill toggle (8-byte struct rfkill_event)
// idx < 0 -> RFKILL_OP_CHANGE_ALL (3), idx >= 0 -> RFKILL_OP_CHANGE (2)
fn nl_rfkill_set(idx: int, soft: int) -> int:
    fd := open("/dev/rfkill", 1, 0) // O_WRONLY
    if fd < 0:
        return -1
    ev := mem_alloc(8)
    _nl_zero(ev, 8)
    if idx < 0:
        _nl_write_u32_le(ev, 0, 0)
        ptr_write_u8(ptr_add(ev, 4), 0) // RFKILL_TYPE_ALL
        ptr_write_u8(ptr_add(ev, 5), 3) // RFKILL_OP_CHANGE_ALL
    else:
        _nl_write_u32_le(ev, 0, idx)
        ptr_write_u8(ptr_add(ev, 4), 0)
        ptr_write_u8(ptr_add(ev, 5), 2) // RFKILL_OP_CHANGE
    ptr_write_u8(ptr_add(ev, 6), soft & 1)
    ptr_write_u8(ptr_add(ev, 7), 0)
    w := write(fd, ev, 8)
    _c := close(fd)
    mem_free(ev)
    return 0 if w == 8 else -2

// Direct wpa_supplicant AF_UNIX SOCK_DGRAM control socket command (zero subprocesses)
fn wpa_ctrl_cmd(iface: string, cmd: string) -> (int, string):
    fd := socket(1, 2, 0) // AF_UNIX=1, SOCK_DGRAM=2
    if fd < 0:
        return (-1, "")

    pid := getpid()
    cli_path := f"/tmp/cl_wpa_{pid}"
    _u := unlink(cli_path)

    // struct sockaddr_un: sun_family (u16=1) + sun_path[108] = 110 bytes
    cli_sa := mem_alloc(110)
    _nl_zero(cli_sa, 110)
    _nl_write_u16_le(cli_sa, 0, 1)
    _nl_copy_str(cli_sa, 2, cli_path, 107)
    if bind(fd, cli_sa, 110) < 0:
        mem_free(cli_sa)
        _c := close(fd)
        return (-2, "")
    mem_free(cli_sa)

    srv_path := f"/var/run/wpa_supplicant/{iface}"
    srv_sa := mem_alloc(110)
    _nl_zero(srv_sa, 110)
    _nl_write_u16_le(srv_sa, 0, 1)
    _nl_copy_str(srv_sa, 2, srv_path, 107)
    if connect(fd, srv_sa, 110) < 0:
        mem_free(srv_sa)
        _c := close(fd)
        _u2 := unlink(cli_path)
        return (-3, "")
    mem_free(srv_sa)

    // SO_RCVTIMEO = 20 on Linux (SOL_SOCKET = 1): 16-byte struct timeval (2s)
    tv := mem_alloc(16)
    _nl_zero(tv, 16)
    ptr_write_i32(tv, 2)
    _so := setsockopt(fd, 1, 20, tv, 16)
    mem_free(tv)

    clen := len(cmd)
    sbuf := mem_alloc(clen + 1)
    _nl_copy_str(sbuf, 0, cmd, clen)
    sent := send(fd, sbuf, clen, 0)
    mem_free(sbuf)
    if sent < 0:
        _c := close(fd)
        _u3 := unlink(cli_path)
        return (-4, "")

    rbuf := mem_alloc(8192)
    _nl_zero(rbuf, 8192)
    n := recv(fd, rbuf, 8191, 0)
    _c := close(fd)
    _u4 := unlink(cli_path)
    if n <= 0:
        mem_free(rbuf)
        return (-5, "")
    ptr_write_u8(ptr_add(rbuf, n), 0)
    out := cstr_to_str(rbuf)
    mem_free(rbuf)
    return (0, out)

// Save terminal state and enable/disable raw non-canonical no-echo mode on stdin (fd=0)
fn tui_term_save() -> ptr:
    t := mem_alloc(64)
    _nl_zero(t, 64)
    _rc := tcgetattr(0, t)
    return t

fn tui_term_set_raw(saved: ptr):
    raw := mem_alloc(64)
    mut i := 0
    while i < 64:
        ptr_write_u8(ptr_add(raw, i), ptr_read_u8(ptr_add(saved, i)))
        i += 1
    // c_lflag at offset 12: clear ICANON (2) and ECHO (8) -> mask ~10
    lflag := _nl_read_u32_le(raw, 12)
    _nl_write_u32_le(raw, 12, lflag & (~10))
    _rc := tcsetattr(0, 0, raw)
    mem_free(raw)

fn tui_term_restore(saved: ptr):
    _rc := tcsetattr(0, 0, saved)
    mem_free(saved)

// Poll stdin (fd=0) for up to timeout_ms; returns byte code (0 if timeout, 1001=UP, 1002=DOWN)
fn tui_poll_key(timeout_ms: int) -> int:
    pfd := mem_alloc(8)
    _nl_zero(pfd, 8)
    ptr_write_i32(pfd, 0) // fd = 0
    _nl_write_u16_le(pfd, 4, 1) // POLLIN = 1
    rc := poll(pfd, 1, timeout_ms)
    mem_free(pfd)
    if rc <= 0:
        return 0
    buf := mem_alloc(8)
    _nl_zero(buf, 8)
    n := read(0, buf, 4)
    mut code := 0
    if n >= 1:
        b0 := ptr_read_u8(buf) & 255
        if b0 == 27 and n >= 3:
            b1 := ptr_read_u8(ptr_add(buf, 1)) & 255
            b2 := ptr_read_u8(ptr_add(buf, 2)) & 255
            if b1 == 91 and b2 == 65:
                code = 1001 // Up arrow
            elif b1 == 91 and b2 == 66:
                code = 1002 // Down arrow
            else:
                code = 27
        else:
            code = b0
    mem_free(buf)
    return code
