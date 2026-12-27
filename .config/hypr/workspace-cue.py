"""Brief, click-through monitor cues for Hyprland workspace switches."""
import json
import os
import socket
import subprocess
import time

import cairo
import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
gi.require_version("GtkLayerShell", "0.1")
from gi.repository import Gdk, GLib, GLibUnix, Gtk, GtkLayerShell as Layer

DURATION = 0.80
DIM = 0.40
BLUE = (0.22, 0.72, 1.0)


def paint(cr, width, height, active, alpha):
    cr.set_operator(cairo.OPERATOR_SOURCE)
    cr.set_source_rgba(0, 0, 0, 0 if active else DIM * alpha)
    cr.paint()
    if active:
        for inset in range(24):
            strength = 1 if inset < 5 else 0.48 * ((24 - inset) / 19) ** 2
            cr.set_source_rgba(*BLUE, alpha * strength)
            cr.set_line_width(1)
            cr.rectangle(inset + .5, inset + .5,
                         width - 2 * inset - 1, height - 2 * inset - 1)
            cr.stroke()


def overlay(monitor, active, start):
    window = Gtk.Window()
    window.set_app_paintable(True)
    window.set_visual(window.get_screen().get_rgba_visual())
    Layer.init_for_window(window)
    Layer.set_namespace(window, "workspace-cue")
    Layer.set_layer(window, Layer.Layer.OVERLAY)
    Layer.set_monitor(window, monitor)
    Layer.set_exclusive_zone(window, -1)
    Layer.set_keyboard_mode(window, Layer.KeyboardMode.NONE)
    for edge in (Layer.Edge.LEFT, Layer.Edge.RIGHT, Layer.Edge.TOP, Layer.Edge.BOTTOM):
        Layer.set_anchor(window, edge, True)

    def draw(widget, cr):
        t = (time.monotonic() - start) / DURATION
        alpha = min(1, max(0, (1 - t) / .60))
        paint(cr, widget.get_allocated_width(), widget.get_allocated_height(), active, alpha)
        return True

    window.connect("draw", draw)
    window.realize()
    window.get_window().input_shape_combine_region(cairo.Region(), 0, 0)
    window.show()
    return window


class Cue:
    def __init__(self):
        self.windows = []
        self.pending = b""
        self.scheduled = False

    def tick(self):
        if time.monotonic() - self.start >= DURATION:
            self.clear()
            return False
        for window in self.windows:
            window.queue_draw()
        return True

    def clear(self):
        for window in self.windows:
            window.destroy()
        self.windows.clear()

    def flash(self):
        self.scheduled = False
        display = Gdk.Display.get_default()
        monitors = [display.get_monitor(i) for i in range(display.get_n_monitors())]
        if self.windows:
            GLib.source_remove(self.timer)
        self.clear()
        if len(monitors) < 2:
            return
        try:
            outputs = json.loads(subprocess.check_output(
                ["hyprctl", "-j", "monitors"], timeout=.3))
            focused = next(m for m in outputs if m["focused"])
        except (subprocess.SubprocessError, ValueError, StopIteration, OSError):
            return
        # Both APIs report logical coordinates, including negative offsets.
        targets = [m for m in monitors if (m.get_geometry().x, m.get_geometry().y)
                   == (focused["x"], focused["y"])]
        if len(targets) != 1:
            return
        self.start = time.monotonic()
        for monitor in monitors:
            self.windows.append(overlay(monitor, monitor is targets[0], self.start))
        self.timer = GLib.timeout_add(16, self.tick)

    def receive(self, fd, condition):
        data = os.read(fd, 65536)
        if not data:
            Gtk.main_quit()
            return False
        *events, self.pending = (self.pending + data).split(b"\n")
        # Merge the shortcut and native workspace events before querying focus.
        if not self.scheduled and any(
            event == b"custom>>workspace-cue" or event.startswith(b"workspacev2>>")
            for event in events
        ):
            self.scheduled = True
            GLib.timeout_add(20, self.flash)
        return True


if __name__ == "__main__":
    path = os.environ["XDG_RUNTIME_DIR"] + "/hypr/" + os.environ["HYPRLAND_INSTANCE_SIGNATURE"]
    with socket.socket(socket.AF_UNIX) as events:
        events.connect(path + "/.socket2.sock")
        GLibUnix.fd_add_full(GLib.PRIORITY_DEFAULT, events.fileno(),
                              GLib.IO_IN | GLib.IO_HUP, Cue().receive)
        Gtk.main()
