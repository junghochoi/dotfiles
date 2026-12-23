#!/usr/bin/env python3
"""macOS-style frosted glass Control Center popover for Hyprland."""
import os
from pathlib import Path
import shutil
import signal
import subprocess
import sys

PID_FILE = Path(os.environ.get("XDG_RUNTIME_DIR", "/tmp")) / "rice-control-center.pid"

# Single-instance toggle behavior
if PID_FILE.exists():
    try:
        old_pid = int(PID_FILE.read_text().strip())
        if old_pid != os.getpid():
            os.kill(old_pid, signal.SIGTERM)
            PID_FILE.unlink(missing_ok=True)
            raise SystemExit(0)
    except (ValueError, ProcessLookupError, PermissionError):
        PID_FILE.unlink(missing_ok=True)

try:
    import gi
    gi.require_version("Gtk", "3.0")
    from gi.repository import Gdk, GLib, Gtk, Pango
except Exception as err:
    subprocess.run(
        ["notify-send", "-u", "critical", "Control Center",
         f"Install python-gobject and gtk-layer-shell ({err})"],
        check=False,
    )
    raise SystemExit(1)

HAS_LAYER_SHELL = False
try:
    gi.require_version("GtkLayerShell", "0.1")
    from gi.repository import GtkLayerShell
    HAS_LAYER_SHELL = True
except Exception:
    GtkLayerShell = None


def run_out(cmd, default=""):
    try:
        return subprocess.check_output(cmd, text=True, stderr=subprocess.DEVNULL, timeout=1.5).strip()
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


def get_wifi_state():
    if not shutil.which("nmcli"):
        return False, "No nmcli"
    radio = run_out(["nmcli", "radio", "wifi"], "disabled")
    if radio != "enabled":
        return False, "Off"
    active = run_out(["nmcli", "-t", "-f", "ACTIVE,SSID", "dev", "wifi"])
    for line in active.splitlines():
        if line.startswith("yes:"):
            return True, line.split(":", 1)[1] or "Connected"
    return True, "Not connected"


def get_bt_state():
    if not shutil.which("bluetoothctl"):
        return False, "No bluetoothctl"
    info = run_out(["bluetoothctl", "show"])
    powered = "Powered: yes" in info
    if not powered:
        return False, "Off"
    connected = [l for l in run_out(["bluetoothctl", "devices", "Connected"]).splitlines() if l.strip()]
    if connected:
        name = connected[0].split(" ", 2)[-1]
        return True, name if len(connected) == 1 else f"{len(connected)} connected"
    return True, "On"


def get_nightlight_state():
    sf = Path(os.environ.get("XDG_RUNTIME_DIR", "/tmp")) / "rice-nightlight.state"
    on = sf.exists() and sf.read_text().strip() == "on"
    return on, "4000K" if on else "Off"


def get_dnd_state():
    if not shutil.which("swaync-client"):
        return False
    return run_out(["swaync-client", "-D"]).lower() == "true"


def get_theme_info():
    active = Path.home() / ".config/theme/active"
    name = active.resolve().name if active.exists() else "catppuccin"
    is_light = "light" in name or "latte" in name
    return name, is_light


def get_brightness():
    if not shutil.which("brightnessctl"):
        return None
    cur = run_out(["brightnessctl", "get"])
    mx = run_out(["brightnessctl", "max"])
    try:
        return max(1, min(100, int(round(int(cur) * 100 / max(int(mx), 1)))))
    except ValueError:
        return None


def get_volume():
    if not shutil.which("wpctl"):
        return 50, False
    out = run_out(["wpctl", "get-volume", "@DEFAULT_AUDIO_SINK@"])
    muted = "MUTED" in out
    try:
        pct = int(round(float(out.split()[1]) * 100))
    except Exception:
        pct = 50
    return max(0, min(100, pct)), muted


def get_media():
    if not shutil.which("playerctl"):
        return "Nothing playing", "Media idle", False
    status = run_out(["playerctl", "status"])
    if not status:
        return "Nothing playing", "Media idle", False
    title = run_out(["playerctl", "metadata", "title"]) or "Unknown title"
    artist = run_out(["playerctl", "metadata", "artist"]) or run_out(["playerctl", "metadata", "xesam:album"]) or status
    return title, artist, status == "Playing"


CSS_TEMPLATE = """
window {{
    background-color: transparent;
}}
.cc-shell {{
    background-color: @rice_bg_glass;
    border: 1.5px solid @rice_border_glass;
    border-radius: 20px;
    padding: 14px;
    box-shadow: inset 0 1px 0 @rice_sheen;
}}
.cc-card {{
    background-color: @rice_surface_glass;
    border: 1px solid @rice_border_glass;
    border-radius: 15px;
    padding: 10px 12px;
}}
.cc-row-btn {{
    background: transparent;
    border: none;
    border-radius: 11px;
    padding: 5px 6px;
    color: @rice_fg;
    transition: background-color 100ms ease;
}}
.cc-row-btn:hover {{
    background-color: @rice_accent_glass;
}}
.cc-circle {{
    min-width: 32px;
    min-height: 32px;
    border-radius: 999px;
    background-color: @rice_deep_glass;
    color: @rice_muted;
    font-size: 14px;
}}
.cc-circle.active {{
    background-color: @rice_accent;
    color: @rice_deep;
}}
.cc-circle.active-alt {{
    background-color: @rice_accent2;
    color: @rice_deep;
}}
.cc-circle.active-warm {{
    background-color: @rice_yellow;
    color: @rice_deep;
}}
.cc-title {{
    font-family: "JetBrainsMono Nerd Font", sans-serif;
    font-size: 12.5px;
    font-weight: 700;
    color: @rice_fg;
}}
.cc-sub {{
    font-family: "JetBrainsMono Nerd Font", sans-serif;
    font-size: 10.5px;
    color: @rice_muted;
}}
.cc-pill-card {{
    background-color: @rice_surface_glass;
    border: 1px solid @rice_border_glass;
    border-radius: 15px;
    padding: 10px 12px;
    color: @rice_fg;
    transition: all 100ms ease;
}}
.cc-pill-card:hover {{
    border-color: @rice_accent;
}}
.cc-pill-card.active {{
    background-color: @rice_accent_glass;
    border-color: @rice_accent;
}}
.cc-slider-title {{
    font-family: "JetBrainsMono Nerd Font", sans-serif;
    font-size: 11.5px;
    font-weight: 700;
    color: @rice_fg;
}}
.cc-slider-pct {{
    font-family: "JetBrainsMono Nerd Font", sans-serif;
    font-size: 11px;
    color: @rice_muted;
}}
.cc-scale trough {{
    min-height: 16px;
    border-radius: 999px;
    background-color: @rice_deep_glass;
    border: 1px solid @rice_border_glass;
}}
.cc-scale highlight {{
    min-height: 16px;
    border-radius: 999px;
    background-image: linear-gradient(90deg, @rice_accent, @rice_accent2);
}}
.cc-scale slider {{
    min-width: 18px;
    min-height: 18px;
    border-radius: 999px;
    background-color: @rice_fg;
    box-shadow: 0 1px 4px rgba(0, 0, 0, 0.45);
}}
.cc-icon-btn {{
    background-color: @rice_deep_glass;
    border: 1px solid @rice_border_glass;
    border-radius: 12px;
    min-width: 44px;
    min-height: 36px;
    color: @rice_fg;
    font-family: "JetBrainsMono Nerd Font", sans-serif;
    font-size: 15px;
    transition: all 100ms ease;
}}
.cc-icon-btn:hover {{
    background-color: @rice_accent;
    color: @rice_deep;
    border-color: @rice_accent;
}}
.cc-icon-btn.danger:hover {{
    background-color: @rice_red;
    color: @rice_deep;
    border-color: @rice_red;
}}
.cc-mini-btn {{
    background: transparent;
    border: none;
    border-radius: 8px;
    padding: 4px 6px;
    color: @rice_muted;
    font-family: "JetBrainsMono Nerd Font", sans-serif;
    font-size: 12px;
}}
.cc-mini-btn:hover {{
    background-color: @rice_deep_glass;
    color: @rice_fg;
}}
"""


class ControlCenter(Gtk.Window):
    def __init__(self):
        super().__init__(type=Gtk.WindowType.TOPLEVEL)
        self.set_title("Control Center")
        self.set_wmclass("rice-control-center", "rice-control-center")
        self.set_decorated(False)
        self.set_resizable(False)
        self.set_app_paintable(True)
        visual = self.get_screen().get_rgba_visual()
        if visual:
            self.set_visual(visual)

        if HAS_LAYER_SHELL and os.environ.get("WAYLAND_DISPLAY"):
            GtkLayerShell.init_for_window(self)
            GtkLayerShell.set_layer(self, GtkLayerShell.Layer.OVERLAY)
            GtkLayerShell.set_namespace(self, "rice-control-center")
            GtkLayerShell.set_anchor(self, GtkLayerShell.Edge.TOP, True)
            GtkLayerShell.set_anchor(self, GtkLayerShell.Edge.RIGHT, True)
            GtkLayerShell.set_margin(self, GtkLayerShell.Edge.TOP, 54)
            GtkLayerShell.set_margin(self, GtkLayerShell.Edge.RIGHT, 12)
            GtkLayerShell.set_keyboard_mode(self, GtkLayerShell.KeyboardMode.ON_DEMAND)

        self.css_provider = Gtk.CssProvider()
        self.load_css()
        Gtk.StyleContext.add_provider_for_screen(
            Gdk.Screen.get_default(),
            self.css_provider,
            Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION,
        )

        self._updating = False
        self._build_ui()
        self.connect("key-press-event", self._on_key)
        self.connect("focus-out-event", lambda *_: self.quit_app())
        self.connect("destroy", lambda *_: self.quit_app())

    def load_css(self):
        colors_path = Path.home() / ".config/theme/active/colors.css"
        colors = colors_path.read_text() if colors_path.exists() else ""
        self.css_provider.load_from_data((colors + "\n" + CSS_TEMPLATE).encode("utf-8"))

    def quit_app(self):
        PID_FILE.unlink(missing_ok=True)
        Gtk.main_quit()

    def _on_key(self, _widget, event):
        if event.keyval == Gdk.KEY_Escape:
            self.quit_app()
            return True
        return False

    def _make_conn_row(self, icon, title, subtitle, active, active_cls, on_toggle, on_detail=None):
        row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        btn = Gtk.Button()
        btn.get_style_context().add_class("cc-row-btn")
        btn.set_hexpand(True)
        inner = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        circle = Gtk.Label(label=icon)
        circle.get_style_context().add_class("cc-circle")
        if active:
            circle.get_style_context().add_class(active_cls)
        text_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=1)
        text_box.set_valign(Gtk.Align.CENTER)
        t_lbl = Gtk.Label(label=title, xalign=0)
        t_lbl.get_style_context().add_class("cc-title")
        s_lbl = Gtk.Label(label=subtitle, xalign=0)
        s_lbl.get_style_context().add_class("cc-sub")
        s_lbl.set_ellipsize(Pango.EllipsizeMode.END)
        s_lbl.set_max_width_chars(12)
        text_box.pack_start(t_lbl, False, False, 0)
        text_box.pack_start(s_lbl, False, False, 0)
        inner.pack_start(circle, False, False, 0)
        inner.pack_start(text_box, True, True, 0)
        btn.add(inner)
        btn.connect("clicked", lambda *_: on_toggle())
        row.pack_start(btn, True, True, 0)
        if on_detail:
            more = Gtk.Button(label="")
            more.get_style_context().add_class("cc-mini-btn")
            more.set_valign(Gtk.Align.CENTER)
            more.connect("clicked", lambda *_: (on_detail(), self.quit_app()))
            row.pack_end(more, False, False, 0)
        return row, circle, s_lbl

    def _build_ui(self):
        shell = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        shell.get_style_context().add_class("cc-shell")
        shell.set_size_request(356, -1)

        # Row 1: Bento Connectivity (left) + DND & Theme Mode (right)
        top_grid = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)

        conn_card = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        conn_card.get_style_context().add_class("cc-card")
        conn_card.set_hexpand(True)

        wifi_on, wifi_sub = get_wifi_state()
        wifi_row, self.wifi_circle, self.wifi_sub = self._make_conn_row(
            "", "Wi-Fi", wifi_sub, wifi_on, "active",
            self._toggle_wifi, lambda: spawn(["nm-connection-editor"]),
        )
        bt_on, bt_sub = get_bt_state()
        bt_row, self.bt_circle, self.bt_sub = self._make_conn_row(
            "", "Bluetooth", bt_sub, bt_on, "active-alt",
            self._toggle_bt, lambda: spawn(["blueman-manager"]),
        )
        nl_on, nl_sub = get_nightlight_state()
        nl_row, self.nl_circle, self.nl_sub = self._make_conn_row(
            "", "Night Light", nl_sub, nl_on, "active-warm",
            self._toggle_nightlight,
        )
        conn_card.pack_start(wifi_row, False, False, 0)
        conn_card.pack_start(bt_row, False, False, 0)
        conn_card.pack_start(nl_row, False, False, 0)
        top_grid.pack_start(conn_card, True, True, 0)

        right_col = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        right_col.set_size_request(138, -1)

        dnd_on = get_dnd_state()
        self.dnd_btn = Gtk.Button()
        self.dnd_btn.get_style_context().add_class("cc-pill-card")
        if dnd_on:
            self.dnd_btn.get_style_context().add_class("active")
        dnd_box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        self.dnd_icon = Gtk.Label(label="" if dnd_on else "")
        self.dnd_icon.get_style_context().add_class("cc-circle")
        if dnd_on:
            self.dnd_icon.get_style_context().add_class("active-alt")
        dnd_txt = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=1)
        dnd_txt.set_valign(Gtk.Align.CENTER)
        dnd_t = Gtk.Label(label="Focus", xalign=0)
        dnd_t.get_style_context().add_class("cc-title")
        self.dnd_sub = Gtk.Label(label="On" if dnd_on else "Off", xalign=0)
        self.dnd_sub.get_style_context().add_class("cc-sub")
        dnd_txt.pack_start(dnd_t, False, False, 0)
        dnd_txt.pack_start(self.dnd_sub, False, False, 0)
        dnd_box.pack_start(self.dnd_icon, False, False, 0)
        dnd_box.pack_start(dnd_txt, True, True, 0)
        self.dnd_btn.add(dnd_box)
        self.dnd_btn.connect("clicked", lambda *_: self._toggle_dnd())
        right_col.pack_start(self.dnd_btn, True, True, 0)

        theme_name, is_light = get_theme_info()
        self.mode_btn = Gtk.Button()
        self.mode_btn.get_style_context().add_class("cc-pill-card")
        mode_box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        self.mode_icon = Gtk.Label(label="" if is_light else "")
        self.mode_icon.get_style_context().add_class("cc-circle")
        self.mode_icon.get_style_context().add_class("active-warm" if is_light else "active")
        mode_txt = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=1)
        mode_txt.set_valign(Gtk.Align.CENTER)
        self.mode_title = Gtk.Label(label="Light" if is_light else "Dark", xalign=0)
        self.mode_title.get_style_context().add_class("cc-title")
        self.mode_sub = Gtk.Label(label=theme_name, xalign=0)
        self.mode_sub.get_style_context().add_class("cc-sub")
        self.mode_sub.set_ellipsize(Pango.EllipsizeMode.END)
        self.mode_sub.set_max_width_chars(10)
        mode_txt.pack_start(self.mode_title, False, False, 0)
        mode_txt.pack_start(self.mode_sub, False, False, 0)
        mode_box.pack_start(self.mode_icon, False, False, 0)
        mode_box.pack_start(mode_txt, True, True, 0)
        self.mode_btn.add(mode_box)
        self.mode_btn.connect("clicked", lambda *_: self._toggle_theme_mode())
        right_col.pack_start(self.mode_btn, True, True, 0)

        top_grid.pack_start(right_col, False, False, 0)
        shell.pack_start(top_grid, False, False, 0)

        # Row 2: Brightness slider card
        bri = get_brightness()
        if bri is not None:
            bri_card = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
            bri_card.get_style_context().add_class("cc-card")
            bri_hdr = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL)
            b_lbl = Gtk.Label(label="  Display", xalign=0)
            b_lbl.get_style_context().add_class("cc-slider-title")
            self.bri_pct = Gtk.Label(label=f"{bri}%", xalign=1)
            self.bri_pct.get_style_context().add_class("cc-slider-pct")
            bri_hdr.pack_start(b_lbl, True, True, 0)
            bri_hdr.pack_end(self.bri_pct, False, False, 0)
            self.bri_scale = Gtk.Scale.new_with_range(Gtk.Orientation.HORIZONTAL, 5, 100, 1)
            self.bri_scale.set_draw_value(False)
            self.bri_scale.set_value(bri)
            self.bri_scale.get_style_context().add_class("cc-scale")
            self.bri_scale.connect("value-changed", self._on_brightness)
            bri_card.pack_start(bri_hdr, False, False, 0)
            bri_card.pack_start(self.bri_scale, False, False, 0)
            shell.pack_start(bri_card, False, False, 0)

        # Row 3: Sound slider card
        vol, muted = get_volume()
        vol_card = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        vol_card.get_style_context().add_class("cc-card")
        vol_hdr = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=6)
        self.mute_btn = Gtk.Button(label="  Sound (Muted)" if muted else "  Sound")
        self.mute_btn.get_style_context().add_class("cc-mini-btn")
        self.mute_btn.connect("clicked", lambda *_: self._toggle_mute())
        self.vol_pct = Gtk.Label(label=f"{vol}%", xalign=1)
        self.vol_pct.get_style_context().add_class("cc-slider-pct")
        pavu = Gtk.Button(label="")
        pavu.get_style_context().add_class("cc-mini-btn")
        pavu.set_tooltip_text("Open PulseAudio mixer")
        pavu.connect("clicked", lambda *_: (spawn(["pavucontrol"]), self.quit_app()))
        vol_hdr.pack_start(self.mute_btn, False, False, 0)
        vol_hdr.pack_end(pavu, False, False, 0)
        vol_hdr.pack_end(self.vol_pct, False, False, 4)
        self.vol_scale = Gtk.Scale.new_with_range(Gtk.Orientation.HORIZONTAL, 0, 100, 1)
        self.vol_scale.set_draw_value(False)
        self.vol_scale.set_value(vol)
        self.vol_scale.get_style_context().add_class("cc-scale")
        self.vol_scale.connect("value-changed", self._on_volume)
        vol_card.pack_start(vol_hdr, False, False, 0)
        vol_card.pack_start(self.vol_scale, False, False, 0)
        shell.pack_start(vol_card, False, False, 0)

        # Row 4: Media card
        m_title, m_artist, playing = get_media()
        media_card = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        media_card.get_style_context().add_class("cc-card")
        m_info = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        m_info.set_valign(Gtk.Align.CENTER)
        self.m_title_lbl = Gtk.Label(label=m_title, xalign=0)
        self.m_title_lbl.get_style_context().add_class("cc-title")
        self.m_title_lbl.set_ellipsize(Pango.EllipsizeMode.END)
        self.m_title_lbl.set_max_width_chars(20)
        self.m_artist_lbl = Gtk.Label(label=m_artist, xalign=0)
        self.m_artist_lbl.get_style_context().add_class("cc-sub")
        self.m_artist_lbl.set_ellipsize(Pango.EllipsizeMode.END)
        self.m_artist_lbl.set_max_width_chars(20)
        m_info.pack_start(self.m_title_lbl, False, False, 0)
        m_info.pack_start(self.m_artist_lbl, False, False, 0)
        media_card.pack_start(m_info, True, True, 0)

        m_btns = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=4)
        for glyph, action in [("", "previous"), ("" if playing else "", "play-pause"), ("", "next")]:
            b = Gtk.Button(label=glyph)
            b.get_style_context().add_class("cc-mini-btn")
            b.connect("clicked", lambda _w, a=action: self._media_action(a))
            if action == "play-pause":
                self.play_btn = b
            m_btns.pack_start(b, False, False, 0)
        media_card.pack_end(m_btns, False, False, 0)
        shell.pack_start(media_card, False, False, 0)

        # Row 5: Quick dock
        dock = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=6)
        dock.set_homogeneous(True)
        home = str(Path.home())
        actions = [
            ("", "Theme Picker", [f"{home}/.config/theme/theme", "--pick"], False),
            ("", "Wallpapers", [f"{home}/.config/hypr/scripts/wallpaper.sh"], False),
            ("", "Screenshot", [f"{home}/.config/hypr/scripts/screenshot.sh", "region"], False),
            ("", "Color Picker", [f"{home}/.config/hypr/scripts/colorpicker.sh"], False),
            ("", "System Settings", [f"{home}/.config/rice-apps/settings.py"], False),
            ("", "Power Menu", [f"{home}/.config/wlogout/toggle.sh"], True),
        ]
        for glyph, tip, cmd, is_danger in actions:
            b = Gtk.Button(label=glyph)
            b.get_style_context().add_class("cc-icon-btn")
            if is_danger:
                b.get_style_context().add_class("danger")
            b.set_tooltip_text(tip)
            b.connect("clicked", lambda _w, c=cmd: (spawn(c), self.quit_app()))
            dock.pack_start(b, True, True, 0)
        shell.pack_start(dock, False, False, 0)

        self.add(shell)

    def _set_circle(self, widget, active, cls):
        ctx = widget.get_style_context()
        for c in ("active", "active-alt", "active-warm"):
            ctx.remove_class(c)
        if active:
            ctx.add_class(cls)

    def _toggle_wifi(self):
        on, _ = get_wifi_state()
        subprocess.run(["nmcli", "radio", "wifi", "off" if on else "on"], check=False)
        GLib.timeout_add(350, self._refresh_conn)

    def _toggle_bt(self):
        on, _ = get_bt_state()
        subprocess.run(["bluetoothctl", "power", "off" if on else "on"], check=False)
        GLib.timeout_add(350, self._refresh_conn)

    def _toggle_nightlight(self):
        subprocess.run([str(Path.home() / ".config/hypr/scripts/nightlight.sh"), "toggle"], check=False)
        self._refresh_conn()

    def _refresh_conn(self):
        w_on, w_sub = get_wifi_state()
        self._set_circle(self.wifi_circle, w_on, "active")
        self.wifi_sub.set_text(w_sub)
        b_on, b_sub = get_bt_state()
        self._set_circle(self.bt_circle, b_on, "active-alt")
        self.bt_sub.set_text(b_sub)
        n_on, n_sub = get_nightlight_state()
        self._set_circle(self.nl_circle, n_on, "active-warm")
        self.nl_sub.set_text(n_sub)
        return False

    def _toggle_dnd(self):
        subprocess.run(["swaync-client", "-d"], check=False)
        dnd = get_dnd_state()
        self.dnd_icon.set_text("" if dnd else "")
        self._set_circle(self.dnd_icon, dnd, "active-alt")
        self.dnd_sub.set_text("On" if dnd else "Off")
        ctx = self.dnd_btn.get_style_context()
        ctx.add_class("active") if dnd else ctx.remove_class("active")

    def _toggle_theme_mode(self):
        subprocess.run([str(Path.home() / ".config/theme/theme"), "--toggle"], check=False)
        self.load_css()
        name, is_light = get_theme_info()
        self.mode_icon.set_text("" if is_light else "")
        self._set_circle(self.mode_icon, True, "active-warm" if is_light else "active")
        self.mode_title.set_text("Light" if is_light else "Dark")
        self.mode_sub.set_text(name)

    def _on_brightness(self, scale):
        val = int(round(scale.get_value()))
        self.bri_pct.set_text(f"{val}%")
        subprocess.run(["brightnessctl", "set", f"{val}%"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)

    def _on_volume(self, scale):
        val = int(round(scale.get_value()))
        self.vol_pct.set_text(f"{val}%")
        subprocess.run(["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", f"{val}%"], check=False)

    def _toggle_mute(self):
        subprocess.run(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"], check=False)
        vol, muted = get_volume()
        self.mute_btn.set_label("  Sound (Muted)" if muted else "  Sound")
        self.vol_pct.set_text(f"{vol}%")

    def _media_action(self, action):
        subprocess.run(["playerctl", action], check=False)
        GLib.timeout_add(150, self._refresh_media)

    def _refresh_media(self):
        t, a, playing = get_media()
        self.m_title_lbl.set_text(t)
        self.m_artist_lbl.set_text(a)
        self.play_btn.set_label("" if playing else "")
        return False


def main():
    PID_FILE.write_text(str(os.getpid()))
    signal.signal(signal.SIGTERM, lambda *_: Gtk.main_quit())
    win = ControlCenter()
    win.show_all()
    try:
        Gtk.main()
    finally:
        PID_FILE.unlink(missing_ok=True)


if __name__ == "__main__":
    main()
