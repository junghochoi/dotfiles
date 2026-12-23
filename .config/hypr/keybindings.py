"""Show live Hyprland bindings in a searchable, read-only Wofi popup."""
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
    show(["Kitty", "Chrome", "Obsidian", "File manager", "Yazi file manager", "Application launcher", "Toggle Control Center", "Toggle notifications", "System Settings", "Toggle dashboard"])

    rows.append("── RICE & UTILITIES ──")
    show(["Theme picker", "Toggle light/dark theme", "Wallpaper picker", "Toggle night light", "Screenshot region", "Clipboard history", "Color picker", "Power menu", "Lock screen"])
    return "\n".join(rows)


if __name__ == "__main__":
    listing = entries()
    if "--list" in sys.argv:
        print(listing)
    else:
        subprocess.run(
            ["wofi", "--dmenu", "--conf", "/dev/null", "--style",
             str(Path(__file__).with_suffix(".css")), "--cache-file", "/dev/null",
             "--insensitive", "--sort-order", "default", "--width", "1000", "--height", "680",
             "--location", "center", "--prompt", "Shortcuts — search · Esc closes"],
            input=listing, text=True, stdout=subprocess.DEVNULL, check=False,
        )
