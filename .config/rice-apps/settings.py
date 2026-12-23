#!/usr/bin/env python3
"""Unified macOS-style System Settings GUI for Arch + Hyprland dotfiles."""
import json
import os
from pathlib import Path
import platform
import shutil
import subprocess
import tomllib

try:
    import gi
    gi.require_version("Gtk", "3.0")
    from gi.repository import Gdk, GLib, Gtk, Pango
except Exception as err:
    subprocess.run(
        ["notify-send", "-u", "critical", "System Settings",
         f"Install python-gobject first ({err})"],
        check=False,
    )
    raise SystemExit(1)


def run_out(cmd, default=""):
    try:
        return subprocess.check_output(cmd, text=True, stderr=subprocess.DEVNULL, timeout=2).strip()
    except Exception:
        return default


def spawn(cmd):
    subprocess.Popen(
        cmd,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
    )


CSS_TEMPLATE = """
window {{
    background-color: @rice_base;
    color: @rice_fg;
    font-family: "JetBrainsMono Nerd Font", sans-serif;
}}
.sidebar {{
    background-color: @rice_deep;
    border-right: 1px solid @rice_border_glass;
    padding: 14px 10px;
}}
.sidebar-hdr {{
    font-size: 16px;
    font-weight: 800;
    color: @rice_fg;
    padding: 4px 10px 2px 10px;
}}
.sidebar-sub {{
    font-size: 11px;
    color: @rice_muted;
    padding: 0 10px 12px 10px;
}}
.sidebar list {{
    background: transparent;
}}
.sidebar row {{
    border-radius: 10px;
    padding: 9px 12px;
    margin: 2px 0;
    color: @rice_fg;
}}
.sidebar row:hover {{
    background-color: @rice_surface;
}}
.sidebar row:selected {{
    background-color: @rice_accent;
    color: @rice_deep;
    font-weight: 700;
}}
.page-wrap {{
    padding: 22px 26px;
    background-color: @rice_base;
}}
.page-title {{
    font-size: 20px;
    font-weight: 800;
    color: @rice_fg;
    margin-bottom: 4px;
}}
.page-desc {{
    font-size: 12px;
    color: @rice_muted;
    margin-bottom: 14px;
}}
.section-card {{
    background-color: @rice_surface;
    border: 1px solid @rice_border_glass;
    border-radius: 14px;
    padding: 14px 16px;
    margin-bottom: 12px;
}}
.section-title {{
    font-size: 13px;
    font-weight: 700;
    color: @rice_accent;
    margin-bottom: 6px;
}}
.kv-key {{
    font-size: 12.5px;
    color: @rice_muted;
}}
.kv-val {{
    font-size: 12.5px;
    font-weight: 600;
    color: @rice_fg;
}}
.theme-card {{
    background-color: @rice_deep;
    border: 2px solid @rice_border_glass;
    border-radius: 14px;
    padding: 12px 14px;
    color: @rice_fg;
    transition: all 100ms ease;
}}
.theme-card:hover {{
    border-color: @rice_accent;
}}
.theme-card.active {{
    border-color: @rice_accent;
    background-color: @rice_surface;
}}
.action-btn {{
    background-color: @rice_deep;
    border: 1px solid @rice_border_glass;
    border-radius: 10px;
    padding: 8px 14px;
    color: @rice_fg;
    font-weight: 600;
    font-size: 12.5px;
}}
.action-btn:hover {{
    background-color: @rice_accent;
    color: @rice_deep;
    border-color: @rice_accent;
}}
.action-btn.primary {{
    background-color: @rice_accent;
    color: @rice_deep;
    border-color: @rice_accent;
}}
.action-btn.danger:hover {{
    background-color: @rice_red;
    color: @rice_deep;
    border-color: @rice_red;
}}
scale trough {{
    min-height: 10px;
    border-radius: 999px;
    background-color: @rice_deep;
}}
scale highlight {{
    min-height: 10px;
    border-radius: 999px;
    background-image: linear-gradient(90deg, @rice_accent, @rice_accent2);
}}
scale slider {{
    min-width: 16px;
    min-height: 16px;
    border-radius: 999px;
    background-color: @rice_fg;
}}
"""


class SettingsApp(Gtk.Window):
    def __init__(self):
        super().__init__(title="System Settings")
        self.set_wmclass("rice-settings", "rice-settings")
        self.set_default_size(920, 620)
        self.set_position(Gtk.WindowPosition.CENTER)

        self.css_provider = Gtk.CssProvider()
        self.load_css()
        Gtk.StyleContext.add_provider_for_screen(
            Gdk.Screen.get_default(),
            self.css_provider,
            Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION,
        )

        self.theme_cards = {}
        self._build_ui()
        self.connect("key-press-event", self._on_key)
        self.connect("destroy", Gtk.main_quit)

    def load_css(self):
        colors_path = Path.home() / ".config/theme/active/colors.css"
        colors = colors_path.read_text() if colors_path.exists() else ""
        self.css_provider.load_from_data((colors + "\n" + CSS_TEMPLATE).encode("utf-8"))

    def _on_key(self, _w, event):
        if event.keyval == Gdk.KEY_Escape:
            Gtk.main_quit()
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

    def _card(self, title):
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

    def _btn(self, label, callback, style=None):
        b = Gtk.Button(label=label)
        b.get_style_context().add_class("action-btn")
        if style:
            b.get_style_context().add_class(style)
        b.connect("clicked", lambda *_: callback())
        return b

    def _build_ui(self):
        root = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL)

        # Sidebar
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
        self.stack.set_transition_duration(120)

        pages = [
            ("appearance", "  Appearance", self._page_appearance),
            ("network", "  Network", self._page_network),
            ("bluetooth", "  Bluetooth", self._page_bluetooth),
            ("sound", "  Sound", self._page_sound),
            ("displays", "  Displays", self._page_displays),
            ("input", "  Keyboard & IME", self._page_input),
            ("power", "  Power & Battery", self._page_power),
            ("system", "  About & System", self._page_system),
        ]

        listbox = Gtk.ListBox()
        listbox.set_selection_mode(Gtk.SelectionMode.SINGLE)
        for pid, label, builder in pages:
            self.stack.add_named(builder(), pid)
            row = Gtk.ListBoxRow()
            row.page_id = pid
            row.add(Gtk.Label(label=label, xalign=0))
            listbox.add(row)
        listbox.connect("row-selected", lambda _lb, r: self.stack.set_visible_child_name(r.page_id) if r else None)
        listbox.select_row(listbox.get_row_at_index(0))

        sidebar.pack_start(listbox, True, True, 0)
        root.pack_start(sidebar, False, False, 0)
        root.pack_start(self.stack, True, True, 0)
        self.add(root)

    def _apply_theme(self, name):
        subprocess.run([str(Path.home() / ".config/theme/theme"), name], check=False)
        self.load_css()
        self._highlight_active_theme()

    def _toggle_mode(self):
        subprocess.run([str(Path.home() / ".config/theme/theme"), "--toggle"], check=False)
        self.load_css()
        self._highlight_active_theme()

    def _highlight_active_theme(self):
        active = (Path.home() / ".config/theme/active").resolve().name
        for pname, btn in self.theme_cards.items():
            ctx = btn.get_style_context()
            ctx.add_class("active") if pname == active else ctx.remove_class("active")

    def _pick_wallpaper_for_theme(self):
        dlg = Gtk.FileChooserDialog(
            title="Generate Theme From Wallpaper",
            parent=self,
            action=Gtk.FileChooserAction.OPEN,
        )
        dlg.add_buttons(Gtk.STOCK_CANCEL, Gtk.ResponseType.CANCEL, Gtk.STOCK_OPEN, Gtk.ResponseType.OK)
        wp_dir = Path.home() / "Pictures/wallpapers"
        if wp_dir.is_dir():
            dlg.set_current_folder(str(wp_dir))
        if dlg.run() == Gtk.ResponseType.OK:
            path = dlg.get_filename()
            dlg.destroy()
            subprocess.run([str(Path.home() / ".config/theme/theme"), "--from-wallpaper", path], check=False)
            self.load_css()
            self._highlight_active_theme()
        else:
            dlg.destroy()

    def _page_appearance(self):
        scroll, box = self._page_shell(
            "Appearance & Theme",
            "Switch palettes, light/dark mode (GTK, Qt, Dolphin, Chrome, Kitty, Waybar), and wallpapers.",
        )

        palettes_file = Path.home() / ".config/theme/palettes.toml"
        palettes = tomllib.loads(palettes_file.read_text()) if palettes_file.exists() else {}
        active_name = (Path.home() / ".config/theme/active").resolve().name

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
            btn.connect("clicked", lambda _w, n=pname: self._apply_theme(n))
            self.theme_cards[pname] = btn
            grid.attach(btn, idx % 2, idx // 2, 1, 1)
        card.pack_start(grid, False, False, 0)
        box.pack_start(card, False, False, 0)

        actions = self._card("Quick Actions")
        row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        row.pack_start(self._btn("󰔎 Toggle Dark / Light", self._toggle_mode, "primary"), False, False, 0)
        row.pack_start(self._btn(" Wallpaper Picker", lambda: spawn([str(Path.home() / ".config/hypr/scripts/wallpaper.sh")])), False, False, 0)
        row.pack_start(self._btn(" Theme From Image...", self._pick_wallpaper_for_theme), False, False, 0)
        actions.pack_start(row, False, False, 0)

        row2 = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        row2.pack_start(self._btn("Qt6 Settings (qt6ct)", lambda: spawn(["qt6ct"])), False, False, 0)
        row2.pack_start(self._btn("Sync SDDM Login Screen", lambda: spawn(["kitty", "--class", "rice-float", "-e", str(Path.home() / "dotfiles/manual/sddm/install-sddm-theme.sh")])), False, False, 0)
        actions.pack_start(row2, False, False, 0)
        box.pack_start(actions, False, False, 0)
        return scroll

    def _page_network(self):
        scroll, box = self._page_shell("Network & Wi-Fi", "Manage wireless connections and inspect your active IP route.")
        card = self._card("Status")
        radio = run_out(["nmcli", "radio", "wifi"], "unknown")
        ssid = "Disconnected"
        for line in run_out(["nmcli", "-t", "-f", "ACTIVE,SSID", "dev", "wifi"]).splitlines():
            if line.startswith("yes:"):
                ssid = line.split(":", 1)[1]
                break
        ip_line = run_out(["ip", "-4", "-br", "addr", "show", "up"], "Unavailable")
        gw = run_out(["ip", "-4", "route", "show", "default"], "None")

        sw_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
        sw_row.pack_start(Gtk.Label(label="Wi-Fi Radio", xalign=0), True, True, 0)
        sw = Gtk.Switch(active=(radio == "enabled"))
        sw.connect("state-set", lambda _s, st: (subprocess.run(["nmcli", "radio", "wifi", "on" if st else "off"], check=False), False)[1])
        sw_row.pack_end(sw, False, False, 0)
        card.pack_start(sw_row, False, False, 0)

        for k, v in [("Active SSID", ssid), ("Default Route", gw), ("Interfaces", ip_line.splitlines()[0] if ip_line else "None")]:
            r, _ = self._kv(k, v)
            card.pack_start(r, False, False, 0)
        box.pack_start(card, False, False, 0)

        tools = self._card("Network Tools")
        row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        row.pack_start(self._btn("Open Network Manager GUI", lambda: spawn(["nm-connection-editor"]), "primary"), False, False, 0)
        row.pack_start(self._btn("Open nmtui (Terminal Wi-Fi)", lambda: spawn(["kitty", "--class", "rice-float", "-e", "nmtui"])), False, False, 0)
        tools.pack_start(row, False, False, 0)
        box.pack_start(tools, False, False, 0)
        return scroll

    def _page_bluetooth(self):
        scroll, box = self._page_shell("Bluetooth", "Toggle adapter power and manage paired devices.")
        card = self._card("Adapter")
        info = run_out(["bluetoothctl", "show"])
        powered = "Powered: yes" in info
        sw_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
        sw_row.pack_start(Gtk.Label(label="Bluetooth Power", xalign=0), True, True, 0)
        sw = Gtk.Switch(active=powered)
        sw.connect("state-set", lambda _s, st: (subprocess.run(["bluetoothctl", "power", "on" if st else "off"], check=False), False)[1])
        sw_row.pack_end(sw, False, False, 0)
        card.pack_start(sw_row, False, False, 0)

        connected = run_out(["bluetoothctl", "devices", "Connected"])
        dev_text = "\n".join(l.split(" ", 2)[-1] for l in connected.splitlines() if l.strip()) or "No devices connected"
        r, _ = self._kv("Connected", dev_text)
        card.pack_start(r, False, False, 0)
        box.pack_start(card, False, False, 0)

        tools = self._card("Device Manager")
        row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        row.pack_start(self._btn("Open Blueman Manager", lambda: spawn(["blueman-manager"]), "primary"), False, False, 0)
        tools.pack_start(row, False, False, 0)
        box.pack_start(tools, False, False, 0)
        return scroll

    def _page_sound(self):
        scroll, box = self._page_shell("Sound & Audio", "Adjust PipeWire output/input volume or open the full mixer.")
        card = self._card("Output & Microphone")

        def vol_info(target):
            out = run_out(["wpctl", "get-volume", target])
            muted = "MUTED" in out
            try:
                pct = int(round(float(out.split()[1]) * 100))
            except Exception:
                pct = 50
            return max(0, min(100, pct)), muted

        out_pct, out_muted = vol_info("@DEFAULT_AUDIO_SINK@")
        in_pct, in_muted = vol_info("@DEFAULT_AUDIO_SOURCE@")

        for title, target, pct, muted in [
            ("Output Volume", "@DEFAULT_AUDIO_SINK@", out_pct, out_muted),
            ("Microphone", "@DEFAULT_AUDIO_SOURCE@", in_pct, in_muted),
        ]:
            hdr = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
            hdr.pack_start(Gtk.Label(label=title, xalign=0), True, True, 0)
            val_lbl = Gtk.Label(label=f"{pct}%" + (" (Muted)" if muted else ""))
            hdr.pack_end(val_lbl, False, False, 0)
            card.pack_start(hdr, False, False, 0)

            s = Gtk.Scale.new_with_range(Gtk.Orientation.HORIZONTAL, 0, 100, 1)
            s.set_draw_value(False)
            s.set_value(pct)
            s.connect("value-changed", lambda sc, t=target, l=val_lbl: (
                subprocess.run(["wpctl", "set-volume", t, f"{int(round(sc.get_value()))}%"], check=False),
                l.set_text(f"{int(round(sc.get_value()))}%"),
            ))
            card.pack_start(s, False, False, 0)

        row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        row.pack_start(self._btn("Toggle Output Mute", lambda: subprocess.run(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"], check=False)), False, False, 0)
        row.pack_start(self._btn("Toggle Mic Mute", lambda: subprocess.run(["wpctl", "set-mute", "@DEFAULT_AUDIO_SOURCE@", "toggle"], check=False)), False, False, 0)
        row.pack_start(self._btn("Open Pavucontrol Mixer", lambda: spawn(["pavucontrol"]), "primary"), False, False, 0)
        card.pack_start(row, False, False, 4)
        box.pack_start(card, False, False, 0)
        return scroll

    def _page_displays(self):
        scroll, box = self._page_shell("Displays & Night Light", "Inspect connected Hyprland monitors and color temperature.")
        card = self._card("Connected Monitors")
        try:
            monitors = json.loads(run_out(["hyprctl", "-j", "monitors"], "[]"))
        except Exception:
            monitors = []
        if monitors:
            for m in monitors:
                val = f"{m.get('width')}x{m.get('height')} @ {int(round(m.get('refreshRate', 60)))}Hz · scale {m.get('scale', 1)}"
                r, _ = self._kv(f"{m.get('name')} ({m.get('model', '')[:18]})", val)
                card.pack_start(r, False, False, 0)
        else:
            card.pack_start(Gtk.Label(label="Run inside Hyprland to view live monitor layout.", xalign=0), False, False, 0)
        box.pack_start(card, False, False, 0)

        nl = self._card("Night Light (hyprsunset)")
        row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        row.pack_start(self._btn("Neutral (Off)", lambda: subprocess.run(["hyprctl", "hyprsunset", "identity"], check=False)), False, False, 0)
        row.pack_start(self._btn("Warm 4800K", lambda: subprocess.run(["hyprctl", "hyprsunset", "temperature", "4800"], check=False)), False, False, 0)
        row.pack_start(self._btn("Evening 4000K", lambda: subprocess.run(["hyprctl", "hyprsunset", "temperature", "4000"], check=False)), False, False, 0)
        row.pack_start(self._btn("Late Night 3400K", lambda: subprocess.run(["hyprctl", "hyprsunset", "temperature", "3400"], check=False)), False, False, 0)
        nl.pack_start(row, False, False, 0)
        box.pack_start(nl, False, False, 0)
        return scroll

    def _page_input(self):
        scroll, box = self._page_shell("Keyboard & Input Method", "Switch EN/KO input, configure Fcitx5, or browse Hyprland shortcuts.")
        card = self._card("Fcitx5 Input Method")
        im = run_out(["fcitx5-remote", "-n"], "keyboard-us")
        r, im_lbl = self._kv("Current Input", "KO (Hangul)" if "hangul" in im else f"EN ({im})")
        card.pack_start(r, False, False, 0)

        def switch_im():
            subprocess.run([str(Path.home() / ".config/hypr/scripts/ime.sh"), "toggle"], check=False)
            new_im = run_out(["fcitx5-remote", "-n"], "keyboard-us")
            im_lbl.set_text("KO (Hangul)" if "hangul" in new_im else f"EN ({new_im})")

        row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        row.pack_start(self._btn("Switch EN / KO", switch_im, "primary"), False, False, 0)
        row.pack_start(self._btn("Open Fcitx5 Config", lambda: spawn(["fcitx5-configtool"])), False, False, 0)
        row.pack_start(self._btn("Keyboard Shortcuts (Super+F1)", lambda: spawn(["python3", str(Path.home() / "dotfiles/.config/hypr/keybindings.py")])), False, False, 0)
        card.pack_start(row, False, False, 4)
        box.pack_start(card, False, False, 0)
        return scroll

    def _page_power(self):
        scroll, box = self._page_shell("Power & Battery", "Monitor battery health, active power daemon, and session actions.")
        card = self._card("Battery (BAT0)")
        bat_dir = Path("/sys/class/power_supply/BAT0")
        if bat_dir.exists():
            def rd(name, default="—"):
                p = bat_dir / name
                return p.read_text().strip() if p.exists() else default
            cap = rd("capacity")
            status = rd("status")
            pw_uw = rd("power_now", "0")
            watts = f"{int(pw_uw) / 1_000_000:.1f} W" if pw_uw.isdigit() and int(pw_uw) > 0 else "0.0 W"
            cycles = rd("cycle_count")
            for k, v in [("Charge", f"{cap}% ({status})"), ("Power Draw", watts), ("Cycle Count", cycles)]:
                r, _ = self._kv(k, v)
                card.pack_start(r, False, False, 0)
        else:
            card.pack_start(Gtk.Label(label="No BAT0 battery detected.", xalign=0), False, False, 0)
        box.pack_start(card, False, False, 0)

        pcard = self._card("Power Management")
        if shutil.which("tlp-stat") and run_out(["systemctl", "is-active", "tlp.service"]) == "active":
            r, _ = self._kv("Backend", "TLP (configured via dotfiles/tlp.conf)")
            pcard.pack_start(r, False, False, 0)
        elif shutil.which("powerprofilesctl"):
            cur = run_out(["powerprofilesctl", "get"], "balanced")
            r, prof_lbl = self._kv("Active Profile", cur)
            pcard.pack_start(r, False, False, 0)
            prow = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
            for p in ("power-saver", "balanced", "performance"):
                prow.pack_start(self._btn(p.title(), lambda mode=p, l=prof_lbl: (
                    subprocess.run(["powerprofilesctl", "set", mode], check=False),
                    l.set_text(mode),
                )), False, False, 0)
            pcard.pack_start(prow, False, False, 0)
        else:
            r, _ = self._kv("Backend", "Kernel default (install tlp or power-profiles-daemon)")
            pcard.pack_start(r, False, False, 0)

        srow = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        srow.pack_start(self._btn(" Lock", lambda: spawn(["hyprlock"])), False, False, 0)
        srow.pack_start(self._btn(" Suspend", lambda: subprocess.run(["systemctl", "suspend"], check=False)), False, False, 0)
        srow.pack_start(self._btn(" Power Menu", lambda: spawn([str(Path.home() / ".config/wlogout/toggle.sh")]), "danger"), False, False, 0)
        pcard.pack_start(srow, False, False, 6)
        box.pack_start(pcard, False, False, 0)
        return scroll

    def _page_system(self):
        scroll, box = self._page_shell("About & System", "System information and quick maintenance tools.")
        card = self._card("Hardware & OS")
        os_name = run_out(["sh", "-c", ". /etc/os-release && echo \"$PRETTY_NAME\""], platform.system())
        hypr_ver = run_out(["hyprctl", "version"]).splitlines()[0] if shutil.which("hyprctl") else "N/A"
        uptime = run_out(["uptime", "-p"], "—")
        mem = run_out(["free", "-h"]).splitlines()
        mem_str = mem[1].split()[2] + " / " + mem[1].split()[1] if len(mem) > 1 else "—"
        for k, v in [
            ("OS", os_name),
            ("Kernel", platform.release()),
            ("Hyprland", hypr_ver[:42]),
            ("Memory", mem_str),
            ("Uptime", uptime),
        ]:
            r, _ = self._kv(k, v)
            card.pack_start(r, False, False, 0)
        box.pack_start(card, False, False, 0)

        tcard = self._card("Tools")
        row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        row.pack_start(self._btn("Open btop", lambda: spawn(["kitty", "--class", "rice-float", "-e", "btop"]), "primary"), False, False, 0)
        row.pack_start(self._btn("Run fastfetch", lambda: spawn(["kitty", "--class", "rice-float", "-e", "sh", "-c", "fastfetch; read -n 1"])), False, False, 0)
        row.pack_start(self._btn("Reload Hyprland & Waybar", lambda: (
            subprocess.run(["hyprctl", "reload"], check=False),
            subprocess.run(["pkill", "-USR2", "-x", "waybar"], check=False),
            subprocess.run(["swaync-client", "-rs"], check=False),
        )), False, False, 0)
        tcard.pack_start(row, False, False, 0)
        box.pack_start(tcard, False, False, 0)
        return scroll


def main():
    win = SettingsApp()
    win.show_all()
    Gtk.main()


if __name__ == "__main__":
    main()
