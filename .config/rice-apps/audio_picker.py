"""Shared playback device selector for Control Center and Sound settings."""
from gi.repository import GLib, Gtk, Pango

import sysinfo as si


class OutputPicker(Gtk.Grid):
    def __init__(self, pool, refresh_levels, compact=False):
        super().__init__(column_homogeneous=True, column_spacing=6, row_spacing=6)
        self.pool = pool
        self.refresh_levels = refresh_levels
        self.compact = compact
        self.devices = None
        self.busy = False
        self.pending = None
        self.timer = None
        self.connect("map", self._start)
        self.connect("unmap", self._stop)

    def _start(self, *_):
        # Control Center preloads the first snapshot before mapping.
        if not self.compact:
            self._refresh()
        self.timer = GLib.timeout_add_seconds(3, self._refresh)

    def _stop(self, *_):
        if self.timer is not None:
            GLib.source_remove(self.timer)
            self.timer = None

    def _refresh(self, target=None):
        if self.busy:
            if target:
                self.pending = target
            return True
        self.busy = True
        if target:
            self.set_sensitive(False)

        def work():
            error = si.select_output(target) if target else ""
            devices = si.audio_outputs()
            GLib.idle_add(self._render, devices, error)

        self.pool.submit(work)
        return True

    def _render(self, devices, error):
        self.busy = False
        if self.pending:
            target, self.pending = self.pending, None
            self._refresh(target)
            return False
        if not self.get_mapped():
            return False
        self.set_sensitive(True)
        return self.populate(devices, error)

    def populate(self, devices, error=""):
        """Build the buttons even before the Control Center is mapped."""
        if devices == self.devices and not error:
            return False
        if self.devices is not None:
            self.pool.submit(self.refresh_levels)
        self.devices = None if error else devices
        for child in self.get_children():
            child.destroy()
        columns = 2 if self.compact and len(devices) > 1 else 1
        for i, (name, label, icon, selected) in enumerate(devices):
            button = Gtk.Button()
            style = button.get_style_context()
            style.add_class("cc-output" if self.compact else "action-btn")
            if selected:
                style.add_class("primary")
            button.set_hexpand(True)
            button.set_tooltip_text(label)
            row = Gtk.Box(spacing=6)
            row.pack_start(Gtk.Label(label=icon), False, False, 0)
            title = Gtk.Label(label=label, xalign=0)
            title.set_ellipsize(Pango.EllipsizeMode.END)
            title.set_max_width_chars(10 if self.compact else 42)
            row.pack_start(title, True, True, 0)
            if selected:
                row.pack_end(Gtk.Label(label="✓"), False, False, 0)
            button.add(row)
            button.connect("clicked", lambda _, sink=name: self._refresh(sink))
            self.attach(button, i % columns, i // columns, 1, 1)
        if error or not devices:
            message = Gtk.Label(label=error or "No audio outputs available", xalign=0)
            message.set_line_wrap(True)
            self.attach(message, 0, len(devices), columns, 1)
        self.show_all()
        return False
