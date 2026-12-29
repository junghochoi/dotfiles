#!/usr/bin/python3
"""Keep GTK loaded and create a new layer surface for each open."""
import fcntl
import os
import signal
import socket
import sys

# Handle repeat clicks before importing GTK. The lock also protects cleanup
# of a stale socket after an unclean shutdown.
daemon = "--daemon" in sys.argv
standalone = "--standalone" in sys.argv
runtime = os.environ.get("XDG_RUNTIME_DIR")
server = None
if runtime and not standalone:
    address = os.path.join(runtime, "rice-control-center.sock")
    lock = open(address + ".lock", "a")
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        if daemon:
            raise SystemExit(0)
        import time
        with socket.socket(socket.AF_UNIX) as client:
            client.settimeout(2)
            for attempt in range(50):
                try:
                    client.connect(address)
                    break
                except (FileNotFoundError, ConnectionRefusedError):
                    time.sleep(0.01)
            else:
                raise SystemExit("Control Center unavailable. Try --standalone")
            try:
                reply = client.recv(128)
            except TimeoutError:
                raise SystemExit("Control Center timed out. Try --standalone")
            if reply not in (b"opened", b"closed"):
                raise SystemExit("Control Center toggle failed. Try --standalone")
            if sys.stderr.isatty():
                print(reply.decode(), file=sys.stderr)
            raise SystemExit(0)
    server = socket.socket(socket.AF_UNIX)
    try:
        if os.path.exists(address):
            os.unlink(address)
        server.bind(address)
        server.listen(8)
        server.setblocking(False)
    except OSError as error:
        print(f"Control Center running without IPC: {error}", file=sys.stderr)
        server.close()
        server = None
        lock.close()

if daemon and server is None:
    raise SystemExit(1)

import concurrent.futures
import json
from pathlib import Path
import subprocess
import time

sys.path.insert(0, str(Path(__file__).resolve().parent))

try:
    import gi
    gi.require_version("Gdk", "3.0")
    gi.require_version("Gtk", "3.0")
    gi.require_version("Pango", "1.0")
    from gi.repository import Gdk, GLib, Gtk, Pango
except Exception as err:
    subprocess.run(
        ["notify-send", "-u", "critical", "Control Center",
         f"Install python-gobject: sudo pacman -S python-gobject gtk-layer-shell ({err})"],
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

import sysinfo as si
from audio_picker import OutputPicker


def _panel_top_margin():
    try:
        cfg = json.loads((Path.home() / ".config/swaync/config.json").read_text())
        return int(cfg["control-center-margin-top"])
    except (OSError, ValueError, KeyError, TypeError):
        return 12


CSS_TEMPLATE = """
window {
    background-color: transparent;
}
.cc-shell {
    background-color: @rice_bg_glass;
    border: 1.5px solid @rice_border_glass;
    border-radius: 22px;
    padding: 14px;
    box-shadow: inset 0 1px 0 @rice_sheen;
}
.cc-card {
    background-color: @rice_surface_glass;
    border: 1px solid @rice_border_glass;
    border-radius: 16px;
    padding: 10px 12px;
}
.cc-row-btn {
    background: transparent;
    border: none;
    border-radius: 11px;
    padding: 5px 6px;
    color: @rice_fg;
    transition: background-color 80ms ease;
}
.cc-row-btn:hover {
    background-color: @rice_accent_glass;
}
.cc-circle {
    min-width: 32px;
    min-height: 32px;
    border-radius: 999px;
    background-color: @rice_deep_glass;
    color: @rice_muted;
    font-family: "0xProto Nerd Font Propo", "JetBrainsMono Nerd Font", "Hack Nerd Font", sans-serif;
    font-size: 14px;
}
.cc-circle.on-accent {
    background-color: @rice_accent;
    color: @rice_deep;
}
.cc-circle.on-alt {
    background-color: @rice_accent2;
    color: @rice_deep;
}
.cc-circle.on-warm {
    background-color: @rice_yellow;
    color: @rice_deep;
}
.cc-title {
    font-family: "JetBrainsMono Nerd Font", "0xProto Nerd Font Propo", sans-serif;
    font-size: 12.5px;
    font-weight: 700;
    color: @rice_fg;
}
.cc-sub {
    font-family: "JetBrainsMono Nerd Font", "0xProto Nerd Font Propo", sans-serif;
    font-size: 10.5px;
    color: @rice_muted;
}
.cc-pill-card {
    background-color: @rice_surface_glass;
    border: 1px solid @rice_border_glass;
    border-radius: 16px;
    padding: 10px 11px;
    color: @rice_fg;
    transition: all 80ms ease;
}
.cc-pill-card:hover {
    border-color: @rice_accent;
}
.cc-pill-card.active {
    background-color: @rice_accent_glass;
    border-color: @rice_accent;
}
.cc-mute {
    background: transparent;
    box-shadow: none;
    border: none;
    min-height: 0;
    min-width: 0;
    padding: 0;
    color: @rice_muted;
}
.cc-mute:hover, .cc-mute:hover label { color: @rice_accent; }
.cc-output {
    background: @rice_deep_glass;
    border: 1px solid @rice_border_glass;
    border-radius: 10px;
    box-shadow: none;
    min-height: 0;
    padding: 5px 7px;
    color: @rice_fg;
    font-size: 11px;
}
.cc-output:hover { border-color: @rice_accent; }
.cc-output.primary {
    background: @rice_accent_glass;
    border-color: @rice_accent;
    color: @rice_accent;
}
.cc-slider-title {
    font-family: "JetBrainsMono Nerd Font", "0xProto Nerd Font Propo", sans-serif;
    font-size: 11.5px;
    font-weight: 700;
    color: @rice_fg;
}
.cc-slider-pct {
    font-family: "JetBrainsMono Nerd Font", sans-serif;
    font-size: 11px;
    color: @rice_muted;
}
.cc-scale trough {
    min-height: 16px;
    border-radius: 999px;
    background-color: @rice_deep_glass;
    border: 1px solid @rice_border_glass;
}
.cc-scale highlight {
    min-height: 16px;
    border-radius: 999px;
    background-image: linear-gradient(90deg, @rice_accent, @rice_accent2);
}
.cc-scale slider {
    min-width: 18px;
    min-height: 18px;
    border-radius: 999px;
    background-color: @rice_fg;
    box-shadow: 0 1px 4px rgba(0, 0, 0, 0.45);
}
.cc-footer-btn {
    background-color: @rice_surface_glass;
    border: 1px solid @rice_border_glass;
    border-radius: 12px;
    padding: 8px 12px;
    color: @rice_fg;
    font-family: "JetBrainsMono Nerd Font", "0xProto Nerd Font Propo", sans-serif;
    font-size: 12px;
    font-weight: 700;
    transition: all 80ms ease;
}
.cc-footer-btn:hover {
    background-color: @rice_accent;
    color: @rice_deep;
    border-color: @rice_accent;
}
.cc-icon-btn {
    background-color: @rice_surface_glass;
    border: 1px solid @rice_border_glass;
    border-radius: 12px;
    min-width: 38px;
    min-height: 36px;
    color: @rice_fg;
    font-family: "0xProto Nerd Font Propo", "JetBrainsMono Nerd Font", "Hack Nerd Font", sans-serif;
    font-size: 14px;
    transition: all 80ms ease;
}
.cc-icon-btn:hover {
    background-color: @rice_accent;
    color: @rice_deep;
    border-color: @rice_accent;
}
.cc-mini-btn {
    background: transparent;
    border: none;
    border-radius: 8px;
    padding: 3px 6px;
    color: @rice_muted;
    font-family: "0xProto Nerd Font Propo", "JetBrainsMono Nerd Font", sans-serif;
    font-size: 12px;
}
.cc-mini-btn:hover {
    background-color: @rice_deep_glass;
    color: @rice_fg;
}
"""


pool = concurrent.futures.ThreadPoolExecutor(max_workers=4)


class ControlCenter(Gtk.Window):
    def __init__(self):
        GLib.set_prgname("rice-control-center")
        super().__init__(type=Gtk.WindowType.TOPLEVEL)
        self.set_title("Control Center")
        self.set_decorated(False)
        self.set_resizable(False)
        visual = self.get_screen().get_rgba_visual()
        if visual:
            self.set_visual(visual)

        if HAS_LAYER_SHELL and os.environ.get("WAYLAND_DISPLAY"):
            GtkLayerShell.init_for_window(self)
            GtkLayerShell.set_layer(self, GtkLayerShell.Layer.OVERLAY)
            GtkLayerShell.set_namespace(self, "rice-control-center")
            GtkLayerShell.set_anchor(self, GtkLayerShell.Edge.TOP, True)
            GtkLayerShell.set_anchor(self, GtkLayerShell.Edge.RIGHT, True)
            GtkLayerShell.set_margin(self, GtkLayerShell.Edge.TOP, _panel_top_margin())
            GtkLayerShell.set_margin(self, GtkLayerShell.Edge.RIGHT, 14)
            GtkLayerShell.set_keyboard_mode(self, GtkLayerShell.KeyboardMode.ON_DEMAND)

        self.css_provider = Gtk.CssProvider()
        self.load_css()
        Gtk.StyleContext.add_provider_for_screen(
            Gdk.Screen.get_default(),
            self.css_provider,
            Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION,
        )

        self._pool = pool
        self._bt_adapter = None
        self._wifi_on = False
        self._bt_on = False
        self._bri_timer = None
        self._vol_timer = None
        self._syncing_sliders = False
        self._closed = False
        self._suppress_focus_until = time.monotonic() + 0.5

        self._build_ui()
        self.connect("key-press-event", self._on_key)
        self.connect("focus-out-event", self._on_focus_out)
        self.connect("destroy", lambda *_: self.quit_app())

        # Size the layer once, before Hyprland starts its fade. Never block
        # the GTK thread or wait indefinitely for a desktop service.
        self._waiting = {"outputs", "levels", "connections"}
        self._open_timeout = GLib.timeout_add(100, self._present_panel)
        self._pool.submit(self._fetch_outputs)
        self._pool.submit(self._fetch_vol_dnd_media)
        self._pool.submit(self._fetch_wifi_bt)

    def _present_panel(self):
        self._open_timeout = None
        if not self._closed:
            self._suppress_focus_until = time.monotonic() + 0.5
            self.show_all()
        return False

    def _ready(self, section):
        self._waiting.discard(section)
        if not self._waiting and self._open_timeout is not None:
            GLib.source_remove(self._open_timeout)
            self._present_panel()

    def load_css(self):
        colors_path = Path.home() / ".config/theme/active/colors.css"
        colors = colors_path.read_text() if colors_path.exists() else ""
        self.css_provider.load_from_data((colors + "\n" + CSS_TEMPLATE).encode("utf-8"))

    def quit_app(self):
        if self._closed:
            return
        self._closed = True
        if self._open_timeout is not None:
            GLib.source_remove(self._open_timeout)
            self._open_timeout = None
        Gtk.StyleContext.remove_provider_for_screen(Gdk.Screen.get_default(), self.css_provider)
        if not self.in_destruction():
            self.destroy()
        if server is None and Gtk.main_level() > 0:
            Gtk.main_quit()

    def _on_focus_out(self, _w, _ev):
        if time.monotonic() < self._suppress_focus_until:
            return False
        GLib.timeout_add(140, self._check_unfocused)
        return False

    def _check_unfocused(self):
        if time.monotonic() >= self._suppress_focus_until and not self.has_toplevel_focus():
            self.quit_app()
        return False

    def _on_key(self, _w, ev):
        if ev.keyval == Gdk.KEY_Escape:
            self.quit_app()
            return True
        return False

    def _set_circle(self, widget, active, cls):
        ctx = widget.get_style_context()
        for c in ("on-accent", "on-alt", "on-warm"):
            ctx.remove_class(c)
        if active:
            ctx.add_class(cls)

    def _conn_row(self, icon, title, subtitle, active, cls, on_toggle, settings_page=None):
        row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=6)
        btn = Gtk.Button()
        btn.get_style_context().add_class("cc-row-btn")
        btn.set_hexpand(True)
        inner = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        circle = Gtk.Label(label=icon)
        circle.get_style_context().add_class("cc-circle")
        if active:
            circle.get_style_context().add_class(cls)
        tb = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=1)
        tb.set_valign(Gtk.Align.CENTER)
        t_lbl = Gtk.Label(label=title, xalign=0)
        t_lbl.get_style_context().add_class("cc-title")
        s_lbl = Gtk.Label(label=subtitle, xalign=0)
        s_lbl.get_style_context().add_class("cc-sub")
        s_lbl.set_ellipsize(Pango.EllipsizeMode.END)
        s_lbl.set_max_width_chars(12)
        s_lbl.set_single_line_mode(True)
        tb.pack_start(t_lbl, False, False, 0)
        tb.pack_start(s_lbl, False, False, 0)
        inner.pack_start(circle, False, False, 0)
        inner.pack_start(tb, True, True, 0)
        btn.add(inner)
        btn.connect("clicked", lambda *_: on_toggle())
        row.pack_start(btn, True, True, 0)
        if settings_page:
            more = Gtk.Button(label="")
            more.get_style_context().add_class("cc-mini-btn")
            more.set_valign(Gtk.Align.CENTER)
            more.set_tooltip_text(f"{title} Settings")
            more.connect("clicked", lambda *_: self._open_settings(settings_page))
            row.pack_end(more, False, False, 0)
        return row, circle, s_lbl

    def _open_settings(self, page="appearance"):
        si.spawn([str(Path.home() / ".config/rice-apps/settings.py"), "--page", page])
        self.quit_app()

    def _build_ui(self):
        shell = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        shell.get_style_context().add_class("cc-shell")
        shell.set_size_request(352, -1)

        # Instant local reads (<0.2ms total!)
        nl_on, nl_sub = si.get_nightlight()
        theme_name, is_light = si.get_theme_info()
        bri = si.get_brightness()

        # Row 1: Bento grid (Connectivity left | Focus + Mode right)
        top = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)

        conn_card = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        conn_card.get_style_context().add_class("cc-card")
        conn_card.set_hexpand(True)

        w_row, self.wifi_circle, self.wifi_sub = self._conn_row(
            "", "Wi-Fi", "…", False, "on-accent", self._toggle_wifi, "network"
        )
        b_row, self.bt_circle, self.bt_sub = self._conn_row(
            "", "Bluetooth", "…", False, "on-alt", self._toggle_bt, "bluetooth"
        )
        n_row, self.nl_circle, self.nl_sub = self._conn_row(
            "", "Night Light", nl_sub, nl_on, "on-warm", self._toggle_nightlight, "displays"
        )
        conn_card.pack_start(w_row, False, False, 0)
        conn_card.pack_start(b_row, False, False, 0)
        conn_card.pack_start(n_row, False, False, 0)
        top.pack_start(conn_card, True, True, 0)

        right = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        right.set_size_request(134, -1)

        self.dnd_btn = Gtk.Button()
        self.dnd_btn.get_style_context().add_class("cc-pill-card")
        db = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        self.dnd_icon = Gtk.Label(label="")
        self.dnd_icon.get_style_context().add_class("cc-circle")
        dt = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=1)
        dt.set_valign(Gtk.Align.CENTER)
        dl = Gtk.Label(label="Focus", xalign=0)
        dl.get_style_context().add_class("cc-title")
        self.dnd_sub = Gtk.Label(label="Off", xalign=0)
        self.dnd_sub.get_style_context().add_class("cc-sub")
        dt.pack_start(dl, False, False, 0)
        dt.pack_start(self.dnd_sub, False, False, 0)
        db.pack_start(self.dnd_icon, False, False, 0)
        db.pack_start(dt, True, True, 0)
        self.dnd_btn.add(db)
        self.dnd_btn.connect("clicked", lambda *_: self._toggle_dnd())
        right.pack_start(self.dnd_btn, True, True, 0)

        self.mode_btn = Gtk.Button()
        self.mode_btn.get_style_context().add_class("cc-pill-card")
        mb = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        self.mode_icon = Gtk.Label(label="" if is_light else "")
        self.mode_icon.get_style_context().add_class("cc-circle")
        self.mode_icon.get_style_context().add_class("on-warm" if is_light else "on-accent")
        mt = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=1)
        mt.set_valign(Gtk.Align.CENTER)
        self.mode_title = Gtk.Label(label="Light" if is_light else "Dark", xalign=0)
        self.mode_title.get_style_context().add_class("cc-title")
        self.mode_sub = Gtk.Label(label=theme_name, xalign=0)
        self.mode_sub.get_style_context().add_class("cc-sub")
        self.mode_sub.set_ellipsize(Pango.EllipsizeMode.END)
        self.mode_sub.set_max_width_chars(10)
        mt.pack_start(self.mode_title, False, False, 0)
        mt.pack_start(self.mode_sub, False, False, 0)
        mb.pack_start(self.mode_icon, False, False, 0)
        mb.pack_start(mt, True, True, 0)
        self.mode_btn.add(mb)
        self.mode_btn.connect("clicked", lambda *_: self._toggle_theme_mode())
        right.pack_start(self.mode_btn, True, True, 0)

        top.pack_start(right, False, False, 0)
        shell.pack_start(top, False, False, 0)

        # Row 2: Brightness (instant from /sys)
        if bri is not None:
            bri_card = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
            bri_card.get_style_context().add_class("cc-card")
            bh = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL)
            bl = Gtk.Label(label="  Display", xalign=0)
            bl.get_style_context().add_class("cc-slider-title")
            self.bri_pct = Gtk.Label(label=f"{bri}%", xalign=1)
            self.bri_pct.get_style_context().add_class("cc-slider-pct")
            bh.pack_start(bl, True, True, 0)
            bh.pack_end(self.bri_pct, False, False, 0)
            self.bri_scale = Gtk.Scale.new_with_range(Gtk.Orientation.HORIZONTAL, 5, 100, 1)
            self.bri_scale.set_draw_value(False)
            self.bri_scale.set_value(bri)
            self.bri_scale.get_style_context().add_class("cc-scale")
            self.bri_scale.connect("value-changed", self._on_brightness)
            bri_card.pack_start(bh, False, False, 0)
            bri_card.pack_start(self.bri_scale, False, False, 0)
            shell.pack_start(bri_card, False, False, 0)

        # Row 3: Sound
        vol_card = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        vol_card.get_style_context().add_class("cc-card")
        vh = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=4)
        self.mute_btn = Gtk.Button(label="  Sound")
        self.mute_btn.get_style_context().add_class("cc-mute")
        self.mute_btn.get_child().get_style_context().add_class("cc-slider-title")
        self.mute_btn.set_tooltip_text("Mute or unmute sound")
        self.mute_btn.connect("clicked", lambda *_: self._toggle_mute())
        self.vol_pct = Gtk.Label(label="…", xalign=1)
        self.vol_pct.get_style_context().add_class("cc-slider-pct")
        smore = Gtk.Button(label="")
        smore.get_style_context().add_class("cc-mute")
        smore.set_tooltip_text("Sound Settings")
        smore.connect("clicked", lambda *_: self._open_settings("sound"))
        vh.pack_start(self.mute_btn, False, False, 0)
        vh.pack_start(smore, False, False, 0)
        vh.pack_end(self.vol_pct, False, False, 0)
        self.vol_scale = Gtk.Scale.new_with_range(Gtk.Orientation.HORIZONTAL, 0, 100, 1)
        self.vol_scale.set_draw_value(False)
        self.vol_scale.set_value(50)
        self.vol_scale.get_style_context().add_class("cc-scale")
        self.vol_scale.connect("value-changed", self._on_volume)
        vol_card.pack_start(vh, False, False, 0)
        vol_card.pack_start(self.vol_scale, False, False, 0)
        self.picker = OutputPicker(self._pool, self._fetch_vol_dnd_media, compact=True)
        self.picker.set_size_request(-1, 28)
        vol_card.pack_start(self.picker, False, False, 0)
        shell.pack_start(vol_card, False, False, 0)

        # Row 4: Now Playing (hidden automatically if idle!)
        self.media_card = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        self.media_card.get_style_context().add_class("cc-card")
        mi = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        mi.set_valign(Gtk.Align.CENTER)
        self.m_title = Gtk.Label(label="", xalign=0)
        self.m_title.get_style_context().add_class("cc-title")
        self.m_title.set_ellipsize(Pango.EllipsizeMode.END)
        self.m_title.set_max_width_chars(21)
        self.m_title.set_single_line_mode(True)
        self.m_artist = Gtk.Label(label="", xalign=0)
        self.m_artist.get_style_context().add_class("cc-sub")
        self.m_artist.set_ellipsize(Pango.EllipsizeMode.END)
        self.m_artist.set_max_width_chars(21)
        self.m_artist.set_single_line_mode(True)
        mi.pack_start(self.m_title, False, False, 0)
        mi.pack_start(self.m_artist, False, False, 0)
        self.media_card.pack_start(mi, True, True, 0)
        mb_box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=2)
        for glyph, act in [("", "previous"), ("", "play-pause"), ("", "next")]:
            b = Gtk.Button(label=glyph)
            b.get_style_context().add_class("cc-mini-btn")
            b.connect("clicked", lambda _w, a=act: self._media_action(a))
            if act == "play-pause":
                self.play_btn = b
            mb_box.pack_start(b, False, False, 0)
        self.media_card.pack_end(mb_box, False, False, 0)
        self.media_card.set_no_show_all(True)
        shell.pack_start(self.media_card, False, False, 0)

        # Row 5: Clean Footer (Settings button + 3 quick capture/style utilities)
        footer = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        settings_btn = Gtk.Button(label="  System Settings")
        settings_btn.get_style_context().add_class("cc-footer-btn")
        settings_btn.set_hexpand(True)
        settings_btn.connect("clicked", lambda *_: self._open_settings("appearance"))
        footer.pack_start(settings_btn, True, True, 0)

        home = str(Path.home())
        for glyph, tip, cmd in [
            ("", "Screenshot", [f"{home}/.config/hypr/scripts/screenshot.sh", "region"]),
            ("", "Color Picker", [f"{home}/.config/hypr/scripts/colorpicker.sh"]),
            ("", "Wallpaper", [f"{home}/.config/hypr/scripts/wallpaper.sh"]),
        ]:
            b = Gtk.Button(label=glyph)
            b.get_style_context().add_class("cc-icon-btn")
            b.set_tooltip_text(tip)
            b.connect("clicked", lambda _w, c=cmd: (si.spawn(c), self.quit_app()))
            footer.pack_end(b, False, False, 0)
        shell.pack_start(footer, False, False, 0)

        self.add(shell)

    def _fetch_outputs(self):
        GLib.idle_add(self._apply_outputs, si.audio_outputs())

    def _apply_outputs(self, devices):
        if not self._closed:
            self.picker.populate(devices)
            self._ready("outputs")
        return False

    def _fetch_wifi_bt(self):
        w_on, w_sub = si.get_wifi_fast()
        bt_on, adapter, devs = si.get_bluetooth_fast()
        connected = [d for d in devs if d["connected"]]
        if not bt_on:
            bt_sub = "Off"
        elif connected:
            bt_sub = connected[0]["name"] if len(connected) == 1 else f"{len(connected)} connected"
        else:
            bt_sub = "On"
        GLib.idle_add(self._apply_wifi_bt, w_on, w_sub, bt_on, adapter, bt_sub)

    def _apply_wifi_bt(self, w_on, w_sub, bt_on, adapter, bt_sub):
        if self._closed:
            return False
        self._wifi_on = w_on
        self._bt_on = bt_on
        self._bt_adapter = adapter
        self._set_circle(self.wifi_circle, w_on, "on-accent")
        self.wifi_sub.set_text(w_sub)
        self._set_circle(self.bt_circle, bt_on, "on-alt")
        self.bt_sub.set_text(bt_sub)
        self._ready("connections")
        return False

    def _fetch_vol_dnd_media(self):
        vol, muted = si.get_volume_wpctl()
        dnd = si.get_dnd()
        media = si.get_media()
        GLib.idle_add(self._apply_vol_dnd_media, vol, muted, dnd, media)

    def _apply_vol_dnd_media(self, vol, muted, dnd, media):
        if self._closed:
            return False
        self._syncing_sliders = True
        self.vol_scale.set_value(vol)
        self.vol_pct.set_text(f"{vol}%")
        self.mute_btn.set_label("  Sound (Muted)" if muted else "  Sound")
        self._syncing_sliders = False

        self.dnd_icon.set_text("" if dnd else "")
        self._set_circle(self.dnd_icon, dnd, "on-alt")
        self.dnd_sub.set_text("On" if dnd else "Off")
        ctx = self.dnd_btn.get_style_context()
        ctx.add_class("active") if dnd else ctx.remove_class("active")

        if media:
            self.m_title.set_text(media["title"])
            self.m_artist.set_text(media["artist"])
            self.play_btn.set_label("" if media["playing"] else "")
            self.media_card.set_no_show_all(False)
            self.media_card.show_all()
        else:
            self.media_card.hide()
        self._ready("levels")
        return False

    def _toggle_wifi(self):
        target = not self._wifi_on
        self._wifi_on = target
        self._set_circle(self.wifi_circle, target, "on-accent")
        self.wifi_sub.set_text("Connecting…" if target else "Off")
        self._pool.submit(lambda: (si.set_wifi_enabled(target), GLib.timeout_add(400, lambda: (self._pool.submit(self._fetch_wifi_bt), False)[1])))

    def _toggle_bt(self):
        target = not self._bt_on
        self._bt_on = target
        self._set_circle(self.bt_circle, target, "on-alt")
        self.bt_sub.set_text("On" if target else "Off")
        self._pool.submit(lambda: (si.set_bluetooth_power(self._bt_adapter, target), GLib.timeout_add(300, lambda: (self._pool.submit(self._fetch_wifi_bt), False)[1])))

    def _toggle_nightlight(self):
        self._pool.submit(lambda: (
            subprocess.run([str(Path.home() / ".config/hypr/scripts/nightlight.sh"), "toggle"], check=False),
            GLib.idle_add(self._refresh_nl),
        ))

    def _refresh_nl(self):
        if self._closed:
            return False
        on, sub = si.get_nightlight()
        self._set_circle(self.nl_circle, on, "on-warm")
        self.nl_sub.set_text(sub)
        return False

    def _toggle_dnd(self):
        self._pool.submit(lambda: (
            subprocess.run(["swaync-client", "-d"], check=False),
            self._fetch_vol_dnd_media(),
        ))

    def _toggle_theme_mode(self):
        self._suppress_focus_until = time.monotonic() + 2.0
        self.mode_sub.set_text("Switching…")
        def _work():
            subprocess.run([str(Path.home() / ".config/theme/theme"), "--toggle"], check=False)
            GLib.idle_add(self._after_theme)
        self._pool.submit(_work)

    def _after_theme(self):
        if self._closed:
            return False
        self.load_css()
        name, is_light = si.get_theme_info()
        self.mode_icon.set_text("" if is_light else "")
        self._set_circle(self.mode_icon, True, "on-warm" if is_light else "on-accent")
        self.mode_title.set_text("Light" if is_light else "Dark")
        self.mode_sub.set_text(name)
        return False

    def _on_brightness(self, scale):
        val = int(round(scale.get_value()))
        self.bri_pct.set_text(f"{val}%")
        if self._bri_timer:
            GLib.source_remove(self._bri_timer)
        self._bri_timer = GLib.timeout_add(25, lambda v=val: (self._pool.submit(subprocess.run, ["brightnessctl", "set", f"{v}%"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False), False)[1])

    def _on_volume(self, scale):
        if self._syncing_sliders:
            return
        val = int(round(scale.get_value()))
        self.vol_pct.set_text(f"{val}%")
        if self._vol_timer:
            GLib.source_remove(self._vol_timer)
        self._vol_timer = GLib.timeout_add(25, lambda v=val: (self._pool.submit(subprocess.run, ["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", f"{v}%"], check=False), False)[1])

    def _toggle_mute(self):
        self._pool.submit(lambda: (
            subprocess.run(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"], check=False),
            self._fetch_vol_dnd_media(),
        ))

    def _media_action(self, action):
        self._pool.submit(lambda: (
            subprocess.run(["playerctl", action], check=False),
            GLib.timeout_add(120, lambda: (self._pool.submit(self._fetch_vol_dnd_media), False)[1]),
        ))


window = None


def toggle():
    global window
    if window is not None and not window._closed:
        window.quit_app()
        window = None
        return b"closed"
    window = ControlCenter()
    return b"opened"


def on_click(*_):
    import traceback
    try:
        peer, _ = server.accept()
        with peer:
            os.write(peer.fileno(), toggle())
    except Exception:
        traceback.print_exc()
    return True


def main():
    GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGTERM, Gtk.main_quit)
    if server is not None:
        GLib.io_add_watch(server.fileno(), GLib.PRIORITY_DEFAULT, GLib.IO_IN, on_click)
    if not daemon:
        toggle()
    try:
        Gtk.main()
    finally:
        if server is not None:
            server.close()
            os.unlink(address)
        pool.shutdown(wait=False)


if __name__ == "__main__":
    main()
