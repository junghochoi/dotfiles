"""Position two outputs in the user's one-rule-per-line Hyprland Lua file."""
import json
import re
import subprocess
from pathlib import Path

CONFIG = Path.home() / ".config/hypr/monitors.lua"


def size(m):
    w, h = m["width"], m["height"]
    if m.get("transform", 0) % 2:
        w, h = h, w
    return round(w / m["scale"]), round(h / m["scale"])


def snap(offset, moving, fixed, tolerance):
    """Project the moving screen onto the nearest touching edge."""
    x, y = offset
    w, h = moving
    u, v = fixed

    def align(value, length, span):
        nearest = min((0, (span-length)//2, span-length), key=lambda n: abs(value-n))
        if abs(nearest-value) <= tolerance:
            return nearest
        overlap = min(length, span, 80)
        return max(overlap-length, min(round(value), span-overlap))

    dx, dy = align(x, w, u), align(y, h, v)
    choices = [(-w, dy), (u, dy), (dx, -h), (dx, v)]
    return min(choices, key=lambda pt: (pt[0]-x)**2 + (pt[1]-y)**2)


def positions(external, laptop, offset):
    x, y = offset
    return {external["name"]: f"{max(x, 0)}x{max(y, 0)}",
            laptop["name"]: f"{max(-x, 0)}x{max(-y, 0)}"}


def configure(source, coords):
    lines = source.splitlines(keepends=True)
    for name, pos in coords.items():
        output = f'output = {json.dumps(name)}'
        matches = [i for i, line in enumerate(lines)
                   if line.startswith("hl.monitor({") and output in line]
        if len(matches) == 1 and 'position = "' in lines[matches[0]]:
            i = matches[0]
            lines[i] = re.sub(r'position = "[^"]*"', f'position = "{pos}"', lines[i])
        elif not matches and name != "eDP-1" and re.fullmatch(r"[A-Za-z0-9_-]+", name):
            lines.insert(0, f'hl.monitor({{ {output}, mode = "preferred", position = "{pos}", scale = "auto" }})\n')
        else:
            raise ValueError(f"Cannot safely update the rule for {name}.")
    return "".join(lines)


def apply_layout(external, laptop, offset):
    current = json.loads(subprocess.check_output(["hyprctl", "-j", "monitors"], timeout=2))
    def signature(monitors):
        return sorted((m["name"], size(m)) for m in monitors)
    if signature(current) != signature([external, laptop]):
        raise ValueError("Displays changed. Reopen Displays and try again.")
    source = CONFIG.read_text()
    updated = configure(source, positions(external, laptop, offset))
    temp = CONFIG.with_suffix(".lua.tmp")
    def save(content):
        temp.write_text(content)
        temp.replace(CONFIG)
        subprocess.run(["hyprctl", "reload"], check=True, timeout=3)
    try:
        save(updated)
    except (OSError, subprocess.SubprocessError):
        save(source)
        raise


def add_editor(box, external, laptop, button):
    from gi.repository import Gtk, Gdk

    sizes = [size(external), size(laptop)]
    names = [external["name"], "Laptop"]
    saved = (external["x"] - laptop["x"], external["y"] - laptop["y"])
    offset = saved
    drag = None
    area = Gtk.DrawingArea()
    area.set_size_request(300, 280)
    area.add_events(Gdk.EventMask.BUTTON_PRESS_MASK | Gdk.EventMask.BUTTON_RELEASE_MASK |
                    Gdk.EventMask.POINTER_MOTION_MASK)
    status = Gtk.Label(xalign=0, wrap=True)
    hint = "Drag either screen. The green line shows where the pointer can cross."

    def update(message=hint):
        status.set_text(message)
        save.set_sensitive(offset != saved)
        reset.set_sensitive(offset != saved)
        area.queue_draw()

    def revert():
        nonlocal offset
        offset = saved
        update()

    def commit():
        nonlocal saved
        try:
            apply_layout(external, laptop, offset)
        except (OSError, ValueError, subprocess.SubprocessError) as exc:
            update(str(exc))
            return
        saved = offset
        update("Layout saved. Drag either screen to adjust it again.")

    def geometry():
        x, y = offset
        (w, h), (u, v) = sizes
        width, height = area.get_allocated_width(), area.get_allocated_height()
        left, top = min(x, 0), min(y, 0)
        right, bottom = max(x+w, u), max(y+h, v)
        scale = max(.001, min((width-56)/(right-left), (height-48)/(bottom-top)))
        a = (width - (left+right)*scale)/2
        b = (height - (top+bottom)*scale)/2
        return scale, [(a+x*scale, b+y*scale), (a, b)]

    def press(_, event):
        nonlocal drag
        if event.button != 1:
            return
        scale, origins = geometry()
        for i, ((x, y), (w, h)) in enumerate(zip(origins, sizes)):
            if x <= event.x <= x+w*scale and y <= event.y <= y+h*scale:
                drag = i, event.x, event.y, offset, scale
                return True

    def move(_, event):
        nonlocal offset
        if drag is None:
            return
        i, x, y, start, scale = drag
        sign = 1 if i == 0 else -1
        raw = (sign*start[0]+(event.x-x)/scale, sign*start[1]+(event.y-y)/scale)
        dx, dy = snap(raw, sizes[i], sizes[1-i], 7/scale)
        offset = sign*dx, sign*dy
        update()
        return True

    def release(_, event):
        nonlocal drag
        if drag is not None and event.button == 1:
            drag = None
            area.queue_draw()
            return True

    def draw(_, cr):
        scale, origins = geometry()
        cr.set_source_rgb(.075, .09, .135)
        cr.paint()
        for i, ((x, y), (w, h)) in enumerate(zip(origins, sizes)):
            w, h = w*scale, h*scale
            cr.rectangle(x, y, w, h)
            cr.set_source_rgb(*[(.16, .32, .52), (.31, .25, .49)][i])
            cr.fill_preserve()
            cr.set_source_rgb(.76, .83, 1)
            cr.set_line_width(2)
            cr.stroke()
            cr.set_font_size(min(15, w/9, h/3))
            bounds = cr.text_extents(names[i])
            cr.move_to(x+(w-bounds.width)/2-bounds.x_bearing, y+(h+bounds.height)/2)
            cr.show_text(names[i])
        (x, y), (a, b) = origins
        (w, h), (u, v) = sizes
        l, r = max(x, a), min(x+w*scale, a+u*scale)
        t, bottom = max(y, b), min(y+h*scale, b+v*scale)
        if min(abs(l-r), abs(t-bottom)) < .01 and min(r-l, bottom-t) >= -.01:
            cr.set_source_rgb(.35, 1, .72)
            cr.set_line_width(5)
            cr.move_to(l, t)
            cr.line_to(r, bottom)
            cr.stroke()

    area.connect("draw", draw)
    area.connect("button-press-event", press)
    area.connect("motion-notify-event", move)
    area.connect("button-release-event", release)
    controls = Gtk.Box(spacing=8)
    reset = button("Reset", revert)
    save = button("Apply layout", commit)
    controls.pack_end(save, False, False, 0)
    controls.pack_end(reset, False, False, 0)
    for widget in (status, area, controls):
        box.pack_start(widget, False, False, 3)
    update()
