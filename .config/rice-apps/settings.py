#!/usr/bin/python3
"""Instant, lazy-loaded macOS-style System Settings GUI for Arch + Hyprland."""
import argparse
import concurrent.futures
import json
import os
from pathlib import Path
import platform
import shutil
import signal
import subprocess
import sys
import tomllib

PID_FILE = Path(os.environ.get("XDG_RUNTIME_DIR", "/tmp")) / "rice-settings.pid"
if PID_FILE.exists():
    try:
        old_pid = int(PID_FILE.read_text().strip())
        if old_pid != os.getpid():
            os.kill(old_pid, signal.SIGTERM)
    except (ValueError, ProcessLookupError, PermissionError):
        pass
    PID_FILE.unlink(missing_ok=True)

sys.path.insert(0, str(Path(__file__).resolve().parent))

try:
    import gi
    gi.require_version("Gdk", "3.0")
    gi.require_version("Gtk", "3.0")
    gi.require_version("Pango", "1.0")
    from gi.repository import Gdk, GLib, Gtk, Pango
except Exception as err:
    subprocess.run(
        ["notify-send", "-u", "critical", "System Settings",
         f"Install python-gobject: sudo pacman -S python-gobject ({err})"],
        check=False,
    )
    raise SystemExit(1)

import sysinfo as si
from audio_picker import OutputPicker


CSS_TEMPLATE = """
window {
    background-color: @rice_base;
    color: @rice_fg;
    font-family: "JetBrainsMono Nerd Font", "0xProto Nerd Font Propo", sans-serif;
}
.sidebar {
    background-color: @rice_deep;
    border-right: 1px solid @rice_border_glass;
    padding: 16px 10px;
}
.sidebar-hdr {
    font-size: 16px;
    font-weight: 800;
    color: @rice_fg;
    padding: 4px 10px 2px 10px;
}
.sidebar-sub {
    font-size: 11px;
    color: @rice_muted;
    padding: 0 10px 14px 10px;
}
.sidebar list {
    background: transparent;
}
.sidebar row {
    border-radius: 10px;
    padding: 9px 12px;
    margin: 2px 0;
    color: @rice_fg;
    font-family: "0xProto Nerd Font Propo", "JetBrainsMono Nerd Font", sans-serif;
}
.sidebar row:hover {
    background-color: @rice_surface;
}
.sidebar row:selected {
    background-color: @rice_accent;
    color: @rice_deep;
    font-weight: 700;
}
.page-wrap {
    padding: 22px 26px;
    background-color: @rice_base;
}
.page-title {
    font-size: 20px;
    font-weight: 800;
    color: @rice_fg;
    margin-bottom: 4px;
}
.page-desc {
    font-size: 12px;
    color: @rice_muted;
    margin-bottom: 14px;
}
.section-card {
    background-color: @rice_surface;
    border: 1px solid @rice_border_glass;
    border-radius: 15px;
    padding: 14px 16px;
    margin-bottom: 12px;
}
.section-title {
    font-size: 12.5px;
    font-weight: 700;
    color: @rice_accent;
    margin-bottom: 6px;
}
.kv-key {
    font-size: 12.5px;
    color: @rice_muted;
}
.kv-val {
    font-size: 12.5px;
    font-weight: 600;
    color: @rice_fg;
}
.list-row {
    background-color: @rice_deep;
    border: 1px solid @rice_border_glass;
    border-radius: 11px;
    padding: 9px 12px;
    margin: 3px 0;
}
.theme-card {
    background-color: @rice_deep;
    border: 2px solid @rice_border_glass;
    border-radius: 14px;
    padding: 12px 14px;
    color: @rice_fg;
    transition: all 80ms ease;
}
.theme-card:hover {
    border-color: @rice_accent;
}
.theme-card.active {
    border-color: @rice_accent;
    background-color: @rice_surface;
}
.action-btn {
    background-color: @rice_deep;
    border: 1px solid @rice_border_glass;
    border-radius: 10px;
    padding: 7px 13px;
    color: @rice_fg;
    font-weight: 600;
    font-size: 12px;
    transition: all 80ms ease;
}
.action-btn:hover {
    background-color: @rice_accent;
    color: @rice_deep;
    border-color: @rice_accent;
}
.action-btn.primary {
    background-color: @rice_accent;
    color: @rice_deep;
    border-color: @rice_accent;
}
.action-btn.danger:hover {
    background-color: @rice_red;
    color: @rice_deep;
    border-color: @rice_red;
}
scale trough {
    min-height: 12px;
    border-radius: 999px;
    background-color: @rice_deep;
}
scale highlight {
    min-height: 12px;
    border-radius: 999px;
    background-image: linear-gradient(90deg, @rice_accent, @rice_accent2);
}
scale slider {
    min-width: 16px;
    min-height: 16px;
    border-radius: 999px;
    background-color: @rice_fg;
}
"""


class SettingsApp(Gtk.Window):
    def __init__(self, initial_page="appearance"):
        GLib.set_prgname("rice-settings")
        super().__init__(title="System Settings")
        self.set_default_size(920, 620)
        self.set_position(Gtk.WindowPosition.CENTER)

        self.css_provider = Gtk.CssProvider()
        self.load_css()
        Gtk.StyleContext.add_provider_for_screen(
            Gdk.Screen.get_default(),
            self.css_provider,
            Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION,
        )

        self._pool = concurrent.futures.ThreadPoolExecutor(max_workers=4)
        self._built = set()
        self._builders = {}
        self.theme_cards = {}
        self._bt_adapter = None
        self._closed = False

        self._build_shell(initial_page)
        self.connect("key-press-event", self._on_key)
        self.connect("destroy", self._on_destroy)

    def _on_destroy(self, *_):
        if self._closed:
            return
        self._closed = True
        self._pool.shutdown(wait=False)
        if Gtk.main_level() > 0:
            Gtk.main_quit()

    def load_css(self):
        colors_path = Path.home() / ".config/theme/active/colors.css"
        colors = colors_path.read_text() if colors_path.exists() else ""
        self.css_provider.load_from_data((colors + "\n" + CSS_TEMPLATE).encode("utf-8"))

    def _on_key(self, _w, ev):
        if ev.keyval == Gdk.KEY_Escape:
            self._on_destroy()
            return True
        return False

    def _page_shell(self, title, desc):
        scroll = Gtk.ScrolledWindow()
        scroll.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        box.get_style_context().add_class("page-wrap")
        t = Gtk.Label(label=title, xalign=0)
        t.get_style_context().add_class("page-title")
        d = Gtk.Label(label=desc, xalign=0)
        d.get_style_context().add_class("page-desc")
        d.set_line_wrap(True)
        box.pack_start(t, False, False, 0)
        box.pack_start(d, False, False, 0)
        scroll.add(box)
        return scroll, box

    def _card(self, title=None):
        c = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        c.get_style_context().add_class("section-card")
        if title:
            lbl = Gtk.Label(label=title, xalign=0)
            lbl.get_style_context().add_class("section-title")
            c.pack_start(lbl, False, False, 0)
        return c

    def _kv(self, key, value):
        row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
        k = Gtk.Label(label=key, xalign=0)
        k.get_style_context().add_class("kv-key")
        v = Gtk.Label(label=value, xalign=1)
        v.get_style_context().add_class("kv-val")
        v.set_ellipsize(Pango.EllipsizeMode.END)
        row.pack_start(k, False, False, 0)
        row.pack_end(v, True, True, 0)
        return row, v

    def _btn(self, label, cb, style=None):
        b = Gtk.Button(label=label)
        b.get_style_context().add_class("action-btn")
        if style:
            b.get_style_context().add_class(style)
        b.connect("clicked", lambda *_: cb())
        return b

    def _build_shell(self, initial_page):
        root = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL)
        sidebar = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        sidebar.get_style_context().add_class("sidebar")
        sidebar.set_size_request(215, -1)

        hdr = Gtk.Label(label="  Settings", xalign=0)
        hdr.get_style_context().add_class("sidebar-hdr")
        sub = Gtk.Label(label="Arch · Hyprland", xalign=0)
        sub.get_style_context().add_class("sidebar-sub")
        sidebar.pack_start(hdr, False, False, 0)
        sidebar.pack_start(sub, False, False, 0)

        self.stack = Gtk.Stack()
        self.stack.set_transition_type(Gtk.StackTransitionType.CROSSFADE)
        self.stack.set_transition_duration(90)

        pages = [
            ("appearance", "  Appearance", self._page_appearance),
            ("network", "  Wi-Fi & Network", self._page_network),
            ("bluetooth", "  Bluetooth", self._page_bluetooth),
            ("sound", "  Sound", self._page_sound),
            ("displays", "  Displays", self._page_displays),
            ("input", "  Keyboard & IME", self._page_input),
            ("power", "  Power & Battery", self._page_power),
            ("system", "  System", self._page_system),
        ]

        listbox = Gtk.ListBox()
        listbox.set_selection_mode(Gtk.SelectionMode.SINGLE)
        initial_row = None
        for pid, label, builder in pages:
            self._builders[pid] = builder
            placeholder = Gtk.Box()
            self.stack.add_named(placeholder, pid)
            row = Gtk.ListBoxRow()
            row.page_id = pid
            row.add(Gtk.Label(label=label, xalign=0))
            listbox.add(row)
            if pid == initial_page:
                initial_row = row

        listbox.connect("row-selected", self._on_select_row)
        sidebar.pack_start(listbox, True, True, 0)
        root.pack_start(sidebar, False, False, 0)
        root.pack_start(self.stack, True, True, 0)
        self.add(root)

        listbox.select_row(initial_row or listbox.get_row_at_index(0))

    def _on_select_row(self, _lb, row):
        if not row:
            return
        pid = row.page_id
        if pid not in self._built:
            self._built.add(pid)
            old = self.stack.get_child_by_name(pid)
            if old:
                self.stack.remove(old)
            widget = self._builders[pid]()
            self.stack.add_named(widget, pid)
            widget.show_all()
        self.stack.set_visible_child_name(pid)

    # --- 1. Appearance (instant local TOML read) ---

    def _apply_theme_async(self, args):
        def _work():
            subprocess.run([str(Path.home() / ".config/theme/theme"), *args], check=False)
            GLib.idle_add(self._after_theme)
        self._pool.submit(_work)

    def _after_theme(self):
        if self._closed:
            return False
        self.load_css()
        active = (Path.home() / ".config/theme/active").resolve().name
        for pname, btn in self.theme_cards.items():
            ctx = btn.get_style_context()
            ctx.add_class("active") if pname == active else ctx.remove_class("active")
        return False

    def _pick_image_theme(self):
        dlg = Gtk.FileChooserDialog(title="Theme From Wallpaper", parent=self, action=Gtk.FileChooserAction.OPEN)
        dlg.add_buttons(Gtk.STOCK_CANCEL, Gtk.ResponseType.CANCEL, Gtk.STOCK_OPEN, Gtk.ResponseType.OK)
        wp = Path.home() / "Pictures/wallpapers"
        if wp.is_dir():
            dlg.set_current_folder(str(wp))
        if dlg.run() == Gtk.ResponseType.OK:
            path = dlg.get_filename()
            dlg.destroy()
            self._apply_theme_async(["--from-wallpaper", path])
        else:
            dlg.destroy()

    def _page_appearance(self):
        scroll, box = self._page_shell(
            "Appearance & Theme",
            "Live theme switcher synced across Hyprland, Waybar, Kitty, GTK 3/4, Chrome, Qt, and Dolphin.",
        )
        pfile = Path.home() / ".config/theme/palettes.toml"
        palettes = tomllib.loads(pfile.read_text()) if pfile.exists() else {}
        active_name, _ = si.get_theme_info()

        card = self._card("Palettes")
        grid = Gtk.Grid(column_spacing=10, row_spacing=10, column_homogeneous=True)
        for idx, (pname, p) in enumerate(palettes.items()):
            btn = Gtk.Button()
            btn.get_style_context().add_class("theme-card")
            if pname == active_name:
                btn.get_style_context().add_class("active")
            vb = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
            title = Gtk.Label(xalign=0)
            title.set_markup(f"<b>{pname}</b>  <small>({p.get('mode', 'dark')})</small>")
            swatches = Gtk.Label(xalign=0)
            dots = " ".join(
                f'<span foreground="#{p[k]}">●</span>'
                for k in ("base", "surface", "accent", "accent2", "green", "yellow", "red")
                if k in p
            )
            swatches.set_markup(f'<span size="large">{dots}</span>')
            vb.pack_start(title, False, False, 0)
            vb.pack_start(swatches, False, False, 0)
            btn.add(vb)
            btn.connect("clicked", lambda _w, n=pname: self._apply_theme_async([n]))
            self.theme_cards[pname] = btn
            grid.attach(btn, idx % 2, idx // 2, 1, 1)
        card.pack_start(grid, False, False, 0)
        box.pack_start(card, False, False, 0)

        act = self._card("Quick Actions")
        r1 = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        r1.pack_start(self._btn("Toggle Dark / Light", lambda: self._apply_theme_async(["--toggle"]), "primary"), False, False, 0)
        r1.pack_start(self._btn("Wallpaper Picker", lambda: si.spawn([str(Path.home() / ".config/hypr/scripts/wallpaper.sh")])), False, False, 0)
        r1.pack_start(self._btn("Theme From Image…", self._pick_image_theme), False, False, 0)
        act.pack_start(r1, False, False, 0)
        r2 = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        r2.pack_start(self._btn("Sync SDDM Login Screen", lambda: si.spawn(["kitty", "--class", "rice-float", "-e", str(Path.home() / "dotfiles/manual/sddm/install-sddm-theme.sh")])), False, False, 0)
        act.pack_start(r2, False, False, 0)
        box.pack_start(act, False, False, 0)
        return scroll

    # --- 2. Native Fast Wi-Fi & Network ---

    def _page_network(self):
        scroll, box = self._page_shell("Wi-Fi & Network", "Instant D-Bus Wi-Fi status and one-click cached network connection.")
        status_card = self._card("Connection")
        sw_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
        sw_row.pack_start(Gtk.Label(label="Wi-Fi Radio", xalign=0), True, True, 0)
        wifi_sw = Gtk.Switch()
        sw_row.pack_end(wifi_sw, False, False, 0)
        status_card.pack_start(sw_row, False, False, 0)

        r_ssid, ssid_val = self._kv("Active Network", "Loading…")
        r_ip, ip_val = self._kv("IP Address", "…")
        status_card.pack_start(r_ssid, False, False, 0)
        status_card.pack_start(r_ip, False, False, 0)
        box.pack_start(status_card, False, False, 0)

        net_card = self._card("Wi-Fi Networks")
        hdr_btns = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        net_list = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        syncing_wifi = [False]
        saved_conns = set()

        def connect_ssid(ssid, secured):
            def _do_connect(password=None):
                cmd = ["nmcli", "dev", "wifi", "connect", ssid]
                if password:
                    cmd += ["password", password]
                self._pool.submit(lambda: (subprocess.run(cmd, check=False), GLib.idle_add(load_networks, False)))

            if not secured or ssid in saved_conns:
                _do_connect()
                return
            dlg = Gtk.Dialog(title=f"Connect to {ssid}", parent=self, flags=0)
            dlg.add_buttons(Gtk.STOCK_CANCEL, Gtk.ResponseType.CANCEL, "Connect", Gtk.ResponseType.OK)
            entry = Gtk.Entry()
            entry.set_visibility(False)
            entry.set_placeholder_text("Wi-Fi password")
            entry.set_activates_default(True)
            dlg.set_default_response(Gtk.ResponseType.OK)
            dlg.get_content_area().set_border_width(12)
            dlg.get_content_area().pack_start(entry, False, False, 6)
            dlg.show_all()
            if dlg.run() == Gtk.ResponseType.OK:
                pw = entry.get_text()
                dlg.destroy()
                _do_connect(pw)
            else:
                dlg.destroy()

        def render_networks(rows):
            if self._closed:
                return False
            for ch in net_list.get_children():
                net_list.remove(ch)
            if not rows:
                net_list.pack_start(Gtk.Label(label="No networks cached. Click Rescan.", xalign=0), False, False, 4)
            for in_use, sig, sec, ssid in rows[:12]:
                row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
                row.get_style_context().add_class("list-row")
                lbl = Gtk.Label(label=f"{'● ' if in_use else ''}{ssid}", xalign=0)
                lbl.set_ellipsize(Pango.EllipsizeMode.END)
                meta = Gtk.Label(label=f"{sig}%{'  ' if sec else ''}", xalign=1)
                meta.get_style_context().add_class("kv-key")
                row.pack_start(lbl, True, True, 0)
                row.pack_end(
                    Gtk.Label(label="Connected") if in_use else self._btn("Connect", lambda s=ssid, sc=bool(sec): connect_ssid(s, sc)),
                    False, False, 0,
                )
                row.pack_end(meta, False, False, 6)
                net_list.pack_start(row, False, False, 0)
            net_list.show_all()
            return False

        def apply_wifi_header(on, active_ssid, ip_short):
            if self._closed:
                return False
            syncing_wifi[0] = True
            wifi_sw.set_active(on)
            syncing_wifi[0] = False
            ssid_val.set_text(active_ssid)
            ip_val.set_text(ip_short)
            return False

        def load_networks(rescan=False):
            def _work():
                on, active_ssid = si.get_wifi_fast()
                ip_txt = si.run_out(["ip", "-4", "-br", "addr", "show", "up"], "—", timeout=0.5)
                ip_short = ip_txt.splitlines()[0] if ip_txt else "—"
                GLib.idle_add(apply_wifi_header, on, active_ssid, ip_short)
                if not on or not shutil.which("nmcli"):
                    GLib.idle_add(render_networks, [])
                    return
                saved = si.run_out(["nmcli", "-t", "-f", "NAME", "con", "show"], "", timeout=0.6).splitlines()
                saved_conns.clear()
                saved_conns.update(saved)
                cmd = ["nmcli", "--rescan", "yes" if rescan else "no", "-t", "-f", "IN-USE,SIGNAL,SECURITY,SSID", "dev", "wifi", "list"]
                raw = si.run_out(cmd, "", timeout=6 if rescan else 1.5)
                seen = set()
                rows = []
                for line in raw.splitlines():
                    parts = line.split(":", 3)
                    if len(parts) < 4 or not parts[3] or parts[3] in seen:
                        continue
                    seen.add(parts[3])
                    rows.append((parts[0] == "*", parts[1], parts[2], parts[3]))
                GLib.idle_add(render_networks, rows)
            self._pool.submit(_work)

        def on_wifi_switch(_s, st):
            if syncing_wifi[0]:
                return False
            self._pool.submit(lambda: (si.set_wifi_enabled(st), GLib.timeout_add(450, lambda: (load_networks(False), False)[1])))
            return False

        wifi_sw.connect("state-set", on_wifi_switch)
        hdr_btns.pack_start(self._btn("Rescan Wi-Fi", lambda: load_networks(True), "primary"), False, False, 0)
        hdr_btns.pack_start(self._btn("Advanced (nm-connection-editor)", lambda: si.spawn(["nm-connection-editor"])), False, False, 0)
        net_card.pack_start(hdr_btns, False, False, 0)
        net_card.pack_start(net_list, False, False, 4)
        box.pack_start(net_card, False, False, 0)

        load_networks(False)
        return scroll

    # --- 3. Native 2ms BlueZ D-Bus Bluetooth ---

    def _page_bluetooth(self):
        scroll, box = self._page_shell("Bluetooth", "Direct BlueZ D-Bus control (instant connect/disconnect without spawning Blueman).")
        card = self._card("Adapter")
        sw_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
        sw_row.pack_start(Gtk.Label(label="Bluetooth Power", xalign=0), True, True, 0)
        bt_sw = Gtk.Switch()
        sw_row.pack_end(bt_sw, False, False, 0)
        card.pack_start(sw_row, False, False, 0)
        box.pack_start(card, False, False, 0)

        dcard = self._card("Paired & Nearby Devices")
        dlist = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        syncing_bt = [False]

        def render_devices(powered, adapter, devices):
            if self._closed:
                return False
            self._bt_adapter = adapter
            syncing_bt[0] = True
            bt_sw.set_active(powered)
            syncing_bt[0] = False
            for ch in dlist.get_children():
                dlist.remove(ch)
            if not powered:
                dlist.pack_start(Gtk.Label(label="Bluetooth is turned off.", xalign=0), False, False, 4)
            elif not devices:
                dlist.pack_start(Gtk.Label(label="No paired devices yet. Use Blueman to pair new devices.", xalign=0), False, False, 4)
            else:
                for dev in devices:
                    row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
                    row.get_style_context().add_class("list-row")
                    bat_s = f" · {dev['battery']}%" if dev["battery"] is not None else ""
                    lbl = Gtk.Label(label=f"{'● ' if dev['connected'] else ''}{dev['name']}{bat_s}", xalign=0)
                    lbl.set_ellipsize(Pango.EllipsizeMode.END)
                    btn = Gtk.Button(label="Disconnect" if dev["connected"] else "Connect")
                    btn.get_style_context().add_class("action-btn")
                    if not dev["connected"]:
                        btn.get_style_context().add_class("primary")
                    def on_dev_click(w, p=dev["path"], conn=(not dev["connected"])):
                        w.set_sensitive(False)
                        w.set_label("Connecting…" if conn else "Disconnecting…")
                        si.bt_device_action_async(p, conn, lambda _ok: refresh())
                    btn.connect("clicked", on_dev_click)
                    row.pack_start(lbl, True, True, 0)
                    row.pack_end(btn, False, False, 0)
                    dlist.pack_start(row, False, False, 0)
            dlist.show_all()
            return False

        def refresh():
            self._pool.submit(lambda: GLib.idle_add(render_devices, *si.get_bluetooth_fast()))

        def on_bt_switch(_s, st):
            if syncing_bt[0]:
                return False
            self._pool.submit(lambda: (si.set_bluetooth_power(self._bt_adapter, st), GLib.timeout_add(300, lambda: (refresh(), False)[1])))
            return False

        bt_sw.connect("state-set", on_bt_switch)
        brow = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        brow.pack_start(self._btn("Refresh", refresh, "primary"), False, False, 0)
        brow.pack_start(self._btn("Pair New Device (Blueman)", lambda: si.spawn(["blueman-manager"])), False, False, 0)
        dcard.pack_start(brow, False, False, 0)
        dcard.pack_start(dlist, False, False, 4)
        box.pack_start(dcard, False, False, 0)

        refresh()
        return scroll

    # --- 4. Sound ---

    def _page_sound(self):
        scroll, box = self._page_shell("Sound & Audio", "Choose where sound plays and adjust volume and microphone levels.")
        card = self._card("Volume")
        sliders = {}
        for title, target in [("Output Volume", "@DEFAULT_AUDIO_SINK@"), ("Microphone", "@DEFAULT_AUDIO_SOURCE@")]:
            hdr = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
            hdr.pack_start(Gtk.Label(label=title, xalign=0), True, True, 0)
            vl = Gtk.Label(label="…")
            hdr.pack_end(vl, False, False, 0)
            card.pack_start(hdr, False, False, 0)
            s = Gtk.Scale.new_with_range(Gtk.Orientation.HORIZONTAL, 0, 100, 1)
            s.set_draw_value(False)
            s.set_value(50)
            sliders[target] = (s, vl)
            card.pack_start(s, False, False, 0)

        timers = {}
        syncing_vol = [True]

        def _populate():
            res = {t: si.get_volume_wpctl(t) for t in sliders}
            def _apply():
                if self._closed:
                    return False
                syncing_vol[0] = True
                for t, (pct, muted) in res.items():
                    s, vl = sliders[t]
                    s.set_value(pct)
                    vl.set_text(f"{pct}%" + (" (Muted)" if muted else ""))
                syncing_vol[0] = False
                return False
            GLib.idle_add(_apply)

        for target, (s, vl) in sliders.items():
            def on_slide(sc, tgt=target, l=vl):
                if syncing_vol[0]:
                    return
                val = int(round(sc.get_value()))
                l.set_text(f"{val}%")
                if timers.get(tgt):
                    GLib.source_remove(timers[tgt])
                timers[tgt] = GLib.timeout_add(
                    25, lambda v=val, t=tgt: (self._pool.submit(subprocess.run, ["wpctl", "set-volume", t, f"{v}%"], check=False), False)[1]
                )
            s.connect("value-changed", on_slide)

        outputs = self._card("Sound Output")
        outputs.pack_start(OutputPicker(self._pool, _populate), False, False, 0)
        box.pack_start(outputs, False, False, 0)
        self._pool.submit(_populate)

        def toggle_mute(tgt):
            self._pool.submit(lambda: (subprocess.run(["wpctl", "set-mute", tgt, "toggle"], check=False), _populate()))

        row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        row.pack_start(self._btn("Mute Output", lambda: toggle_mute("@DEFAULT_AUDIO_SINK@")), False, False, 0)
        row.pack_start(self._btn("Mute Mic", lambda: toggle_mute("@DEFAULT_AUDIO_SOURCE@")), False, False, 0)
        row.pack_start(self._btn("Full Mixer (Pavucontrol)", lambda: si.spawn(["pavucontrol"]), "primary"), False, False, 0)
        card.pack_start(row, False, False, 4)
        box.pack_start(card, False, False, 0)
        return scroll

    # --- 5. Displays & Night Light ---

    def _page_displays(self):
        scroll, box = self._page_shell("Displays & Night Light", "Connected monitors and color temperature.")
        mcard = self._card("Connected Monitors")
        mlist = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        mcard.pack_start(mlist, False, False, 0)
        box.pack_start(mcard, False, False, 0)

        def _load_mons():
            try:
                mons = json.loads(si.run_out(["hyprctl", "-j", "monitors"], "[]", timeout=1.0))
            except Exception:
                mons = []
            def _render():
                if self._closed:
                    return False
                if not mons:
                    mlist.pack_start(Gtk.Label(label="No Hyprland monitors reported.", xalign=0), False, False, 0)
                for m in mons:
                    val = f"{m.get('width')}x{m.get('height')} @ {int(round(m.get('refreshRate', 60)))}Hz · scale {m.get('scale', 1)}"
                    r, _ = self._kv(m.get("name", "?"), val)
                    mlist.pack_start(r, False, False, 0)
                by_name = {m["name"]: m for m in mons}
                if len(mons) == 2 and "eDP-1" in by_name:
                    from display_layout import add_editor
                    laptop = by_name["eDP-1"]
                    ext = next(m for m in mons if m is not laptop)
                    add_editor(mlist, ext, laptop, self._btn)
                elif mons:
                    mlist.pack_start(Gtk.Label(label="Connect one external display with the laptop screen active to arrange them.", xalign=0, wrap=True), False, False, 4)
                mlist.show_all()
                return False
            GLib.idle_add(_render)
        self._pool.submit(_load_mons)

        nl = self._card("Night Light (hyprsunset)")
        row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        state_file = Path(os.environ.get("XDG_RUNTIME_DIR", "/tmp")) / "rice-nightlight.state"

        def apply_nl(temp):
            def _work():
                if temp is None:
                    state_file.write_text("off\n")
                    subprocess.run(["hyprctl", "hyprsunset", "identity"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)
                else:
                    state_file.write_text("on\n")
                    if subprocess.call(["pgrep", "-x", "hyprsunset"], stdout=subprocess.DEVNULL) != 0:
                        si.spawn(["hyprsunset", "-t", str(temp)])
                    else:
                        subprocess.run(["hyprctl", "hyprsunset", "temperature", str(temp)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)
            self._pool.submit(_work)

        for lbl, temp in [
            ("Neutral (Off)", None),
            ("Warm 4800K", 4800),
            ("Evening 4000K", 4000),
            ("Night 3400K", 3400),
        ]:
            row.pack_start(self._btn(lbl, lambda t=temp: apply_nl(t)), False, False, 0)
        nl.pack_start(row, False, False, 0)
        box.pack_start(nl, False, False, 0)
        return scroll

    # --- 6. Keyboard & IME ---

    def _page_input(self):
        scroll, box = self._page_shell("Keyboard & Input Method", "Switch EN/KO input and browse Hyprland shortcuts.")
        card = self._card("Fcitx5 Input")
        r, im_lbl = self._kv("Active Layout", "…")
        card.pack_start(r, False, False, 0)

        def refresh_im():
            def _w():
                im = si.run_out(["fcitx5-remote", "-n"], "keyboard-us", timeout=0.5)
                txt = "KO (Hangul)" if "hangul" in im else f"EN ({im})"
                GLib.idle_add(lambda: (not self._closed and im_lbl.set_text(txt), False)[1])
            self._pool.submit(_w)

        def switch_im():
            self._pool.submit(lambda: (
                subprocess.run([str(Path.home() / ".config/hypr/scripts/ime.sh"), "toggle"], check=False),
                refresh_im(),
            ))

        row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        row.pack_start(self._btn("Switch EN / KO", switch_im, "primary"), False, False, 0)
        row.pack_start(self._btn("Fcitx5 Config", lambda: si.spawn(["fcitx5-configtool"])), False, False, 0)
        row.pack_start(self._btn("Keyboard Shortcuts", lambda: si.spawn(["python3", str(Path.home() / "dotfiles/.config/hypr/keybindings.py")])), False, False, 0)
        card.pack_start(row, False, False, 4)
        box.pack_start(card, False, False, 0)
        refresh_im()
        return scroll

    # --- 7. Power & Battery (instant /sys read) ---

    def _page_power(self):
        scroll, box = self._page_shell("Power & Battery", "Live battery telemetry from /sys and session actions.")
        card = self._card("Battery")
        bat = si.get_battery()
        if bat:
            for k, v in [
                ("Charge", f"{bat['capacity']}% ({bat['status']})"),
                ("Power Draw", bat["watts"]),
                ("Cycle Count", bat["cycles"]),
            ]:
                r, _ = self._kv(k, v)
                card.pack_start(r, False, False, 0)
        else:
            card.pack_start(Gtk.Label(label="No battery detected.", xalign=0), False, False, 0)
        box.pack_start(card, False, False, 0)

        ac = self._card("Session")
        row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        row.pack_start(self._btn("Lock", lambda: si.spawn(["hyprlock"])), False, False, 0)
        row.pack_start(self._btn("Suspend", lambda: subprocess.run(["systemctl", "suspend"], check=False)), False, False, 0)
        row.pack_start(self._btn("Power Menu", lambda: si.spawn([str(Path.home() / ".config/wlogout/toggle.sh")]), "danger"), False, False, 0)
        ac.pack_start(row, False, False, 0)
        box.pack_start(ac, False, False, 0)
        return scroll

    # --- 8. System (instant /proc + /etc reads) ---

    def _page_system(self):
        scroll, box = self._page_shell("About & System", "Instant hardware summary and reload controls.")
        card = self._card("System")
        os_name = "Linux"
        osr = Path("/etc/os-release")
        if osr.exists():
            for line in osr.read_text().splitlines():
                if line.startswith("PRETTY_NAME="):
                    os_name = line.split("=", 1)[1].strip('"')
                    break
        up_s = "—"
        try:
            secs = int(float(Path("/proc/uptime").read_text().split()[0]))
            h, m = divmod(secs // 60, 60)
            up_s = f"{h}h {m}m"
        except Exception:
            pass
        mem_s = "—"
        try:
            mi = {l.split(":")[0]: int(l.split()[1]) for l in Path("/proc/meminfo").read_text().splitlines()[:5]}
            tot = mi["MemTotal"] / 1048576
            used = (mi["MemTotal"] - mi["MemAvailable"]) / 1048576
            mem_s = f"{used:.1f} / {tot:.1f} GiB"
        except Exception:
            pass
        for k, v in [("OS", os_name), ("Kernel", platform.release()), ("Memory", mem_s), ("Uptime", up_s)]:
            r, _ = self._kv(k, v)
            card.pack_start(r, False, False, 0)
        box.pack_start(card, False, False, 0)

        tcard = self._card("Tools")
        row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        row.pack_start(self._btn("Open btop", lambda: si.spawn(["kitty", "--class", "rice-float", "-e", "btop"]), "primary"), False, False, 0)
        row.pack_start(self._btn("Run fastfetch", lambda: si.spawn(["kitty", "--class", "rice-float", "-e", "sh", "-c", "fastfetch; read -n 1"])), False, False, 0)
        row.pack_start(self._btn("Reload Hyprland & Waybar", lambda: self._pool.submit(lambda: (
            subprocess.run(["hyprctl", "reload"], check=False),
            subprocess.run(["pkill", "-USR2", "-x", "waybar"], check=False),
            subprocess.run(["swaync-client", "-rs"], check=False),
        ))), False, False, 0)
        tcard.pack_start(row, False, False, 0)
        box.pack_start(tcard, False, False, 0)
        return scroll


def main():
    parser = argparse.ArgumentParser(description="Rice System Settings")
    parser.add_argument("--page", default="appearance",
                        choices=("appearance", "network", "bluetooth", "sound", "displays", "input", "power", "system"))
    args = parser.parse_args()
    PID_FILE.write_text(str(os.getpid()))
    win = SettingsApp(initial_page=args.page)
    GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGTERM, lambda: (win._on_destroy(), False)[1])
    win.show_all()
    try:
        Gtk.main()
    finally:
        PID_FILE.unlink(missing_ok=True)


if __name__ == "__main__":
    main()
