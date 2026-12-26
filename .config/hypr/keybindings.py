"""Search live Hyprland bindings in a single read-only window."""
import json
from pathlib import Path
import subprocess
import sys


def entries():
    bindings = json.loads(subprocess.check_output(
        ["hyprctl", "-j", "binds"], text=True
    ))
    modifiers = [(64, "Super"), (4, "Ctrl"), (8, "Alt"), (1, "Shift"),
                 (2, "Caps"), (16, "Mod2"), (32, "Mod3"), (128, "Mod5")]
    # Keep the help focused, while taking actual key combinations from Hyprland.
    active = {}
    for binding in bindings:
        if binding.get("submap") or binding["key"] in ("left", "right", "up", "down"):
            continue
        description = binding.get("description", "")
        keys = [name for mask, name in modifiers if binding["modmask"] & mask]
        keys.append(binding["key"] or f'keycode {binding["keycode"]}')
        active[description] = keys

    rows = []

    def show(descriptions, label=None):
        matches = [(name, active[name]) for name in descriptions if name in active]
        if not matches:
            return
        prefixes = {tuple(keys[:-1]) for _, keys in matches}
        if label and len(matches) == len(descriptions) and len(prefixes) == 1:
            keys = matches[0][1][:-1] + ["/".join(keys[-1] for _, keys in matches)]
            rows.append(f'{" + ".join(keys):<36} {label}')
        else:
            for name, keys in matches:
                rows.append(f'{" + ".join(keys):<36} {name}')

    rows.append("── WINDOW MANAGEMENT · H/J/K/L = left/down/up/right ──")
    for action in ("Focus", "Move window", "Swap window"):
        show([f"{action} {direction}" for direction in ("left", "down", "up", "right")], action)
    show(["Close window", "Toggle floating", "Toggle split", "Equalize tiles"])

    rows.append("── WORKSPACE MANAGEMENT ──")
    show([f"Workspace {i}" for i in range(1, 11)], "Switch workspace (0 = 10)")
    show([f"Window to workspace {i}" for i in range(1, 11)], "Move window to workspace")
    show(["Workspace to previous monitor", "Workspace to next monitor"],
         "Move workspace to previous/next display")
    show(["Toggle scratchpad", "Window to scratchpad"])

    rows.append("── MOVE WINDOWS BETWEEN DISPLAYS ──")
    show(["Window to left monitor", "Window to right monitor"], "Move window to left/right display")

    rows.append("── APPLICATION SHORTCUTS ──")
    show(["Kitty", "Chrome", "Obsidian", "File manager", "Yazi file manager", "Application launcher", "Toggle Control Center", "Toggle notifications", "System Settings"])

    rows.append("── RICE & UTILITIES ──")
    show(["Theme picker", "Toggle light/dark theme", "Wallpaper picker", "Toggle night light", "Screenshot region", "Clipboard history", "Color picker", "Power menu", "Lock screen"])
    return "\n".join(rows)


def run_window():
    import gi
    gi.require_version("Gtk", "3.0")
    gi.require_version("Gdk", "3.0")
    from gi.repository import Gdk, Gtk

    def toggle(app):
        windows = app.get_windows()
        if windows:
            windows[0].destroy()
            return

        css = Gtk.CssProvider()
        css.load_from_path(str(Path(__file__).resolve().with_suffix(".css")))
        Gtk.StyleContext.add_provider_for_screen(
            Gdk.Screen.get_default(), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
        )
        window = Gtk.ApplicationWindow(application=app, title="Hyprland Shortcuts")
        window.set_default_size(960, 620)
        window.set_decorated(False)
        window.set_name("shortcuts")
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12, margin=18)
        window.add(box)
        header = Gtk.Box(spacing=12)
        box.pack_start(header, False, False, 0)
        header.pack_start(Gtk.Label(label="Keyboard shortcuts", name="title"), False, False, 0)
        search = Gtk.Entry(placeholder_text="Search shortcuts…")
        header.pack_start(search, True, True, 0)
        close = Gtk.Button(label="Close  ·  Esc")
        close.connect("clicked", lambda *_: window.destroy())
        header.pack_start(close, False, False, 0)

        scroll = Gtk.ScrolledWindow()
        box.pack_start(scroll, True, True, 0)
        rows = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        scroll.add(rows)
        groups = []
        for line in entries().splitlines():
            heading = line.startswith("──")
            label = Gtk.Label(label=line.strip("─ ") if heading else line, xalign=0)
            label.set_name("section" if heading else "binding")
            rows.pack_start(label, False, False, 0)
            if heading:
                groups.append((label, []))
            else:
                groups[-1][1].append(label)
        empty = Gtk.Label(label="No matching shortcuts")
        rows.pack_start(empty, False, False, 0)

        def filter_rows(entry):
            terms = entry.get_text().casefold().split()
            found = False
            for section, items in groups:
                visible = False
                for item in items:
                    text = (section.get_text() + " " + item.get_text()).casefold()
                    match = all(term in text for term in terms)
                    item.set_visible(match)
                    visible |= match
                section.set_visible(visible)
                found |= visible
            empty.set_visible(not found)
            scroll.get_vadjustment().set_value(0)

        def on_key(_, event):
            if event.keyval == Gdk.KEY_Escape:
                window.destroy()
                return True
            return False

        search.connect("changed", filter_rows)
        window.connect("key-press-event", on_key)
        window.show_all()
        filter_rows(search)
        search.grab_focus()

    app = Gtk.Application(application_id="local.hyprland.Shortcuts")
    app.connect("activate", toggle)
    return app.run([sys.argv[0]])


if __name__ == "__main__":
    if "--list" in sys.argv:
        print(entries())
    else:
        sys.exit(run_window())
