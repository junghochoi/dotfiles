"""Fast, zero-bloat D-Bus + /sys hardware backend shared by Control Center and System Settings."""
import os
import re
from pathlib import Path
import shutil
import subprocess

import gi
gi.require_version("Gio", "2.0")
gi.require_version("GLib", "2.0")
from gi.repository import Gio, GLib


def _sys_bus():
    try:
        return Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
    except Exception:
        return None


def spawn(cmd):
    subprocess.Popen(
        cmd,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
    )


def run_out(cmd, default="", timeout=1.2):
    try:
        return subprocess.check_output(cmd, text=True, stderr=subprocess.DEVNULL, timeout=timeout).strip()
    except Exception:
        return default


# --- Instant /sys reads (< 0.1ms) ---

def get_brightness():
    bl_root = Path("/sys/class/backlight")
    if not bl_root.is_dir():
        return None
    for dev in bl_root.iterdir():
        try:
            cur = int((dev / "brightness").read_text().strip())
            mx = int((dev / "max_brightness").read_text().strip())
            if mx > 0:
                return max(1, min(100, int(round(cur * 100 / mx))))
        except Exception:
            continue
    return None


def get_battery():
    for name in ("BAT0", "BAT1"):
        bdir = Path("/sys/class/power_supply") / name
        if not bdir.is_dir():
            continue
        def rd(f, default=""):
            p = bdir / f
            try:
                return p.read_text().strip()
            except Exception:
                return default
        cap = rd("capacity", "0")
        status = rd("status", "Unknown")
        pw = rd("power_now", "0")
        watts = f"{int(pw) / 1_000_000:.1f} W" if pw.isdigit() and int(pw) > 0 else "0.0 W"
        cycles = rd("cycle_count", "—")
        return {"capacity": cap, "status": status, "watts": watts, "cycles": cycles}
    return None


def get_theme_info():
    active = Path.home() / ".config/theme/active"
    name = active.resolve().name if active.exists() else "catppuccin"
    is_light = "light" in name or "latte" in name
    return name, is_light


def get_nightlight():
    sf = Path(os.environ.get("XDG_RUNTIME_DIR", "/tmp")) / "rice-nightlight.state"
    on = sf.exists() and sf.read_text().strip() == "on"
    return on, ("4000K" if on else "Off")


# --- Instant D-Bus queries (~2ms, zero subprocesses!) ---

def get_wifi_fast():
    bus = _sys_bus()
    if not bus:
        return False, "Unavailable"
    try:
        res = bus.call_sync(
            "org.freedesktop.NetworkManager",
            "/org/freedesktop/NetworkManager",
            "org.freedesktop.DBus.Properties",
            "GetAll",
            GLib.Variant("(s)", ("org.freedesktop.NetworkManager",)),
            GLib.VariantType("(a{sv})"),
            Gio.DBusCallFlags.NONE,
            500,
            None,
        )
        props = res.unpack()[0]
        enabled = bool(props.get("WirelessEnabled", False))
        if not enabled:
            return False, "Off"
        for ac_path in props.get("ActiveConnections", []):
            try:
                ac_res = bus.call_sync(
                    "org.freedesktop.NetworkManager",
                    ac_path,
                    "org.freedesktop.DBus.Properties",
                    "GetAll",
                    GLib.Variant("(s)", ("org.freedesktop.NetworkManager.Connection.Active",)),
                    GLib.VariantType("(a{sv})"),
                    Gio.DBusCallFlags.NONE,
                    300,
                    None,
                )
                ac = ac_res.unpack()[0]
                if ac.get("Type") == "802-11-wireless":
                    return True, str(ac.get("Id") or "Connected")
            except Exception:
                continue
        return True, "Not connected"
    except Exception:
        return False, "Unavailable"


def set_wifi_enabled(enabled: bool):
    bus = _sys_bus()
    if bus:
        try:
            bus.call_sync(
                "org.freedesktop.NetworkManager",
                "/org/freedesktop/NetworkManager",
                "org.freedesktop.DBus.Properties",
                "Set",
                GLib.Variant("(ssv)", ("org.freedesktop.NetworkManager", "WirelessEnabled", GLib.Variant("b", enabled))),
                None,
                Gio.DBusCallFlags.NONE,
                500,
                None,
            )
            return
        except Exception:
            pass
    if shutil.which("nmcli"):
        subprocess.run(["nmcli", "radio", "wifi", "on" if enabled else "off"], check=False)


def get_bluetooth_fast():
    """Return (powered, adapter_path, devices_list) in ~2ms via BlueZ D-Bus."""
    bus = _sys_bus()
    if not bus:
        return False, None, []
    try:
        res = bus.call_sync(
            "org.bluez",
            "/",
            "org.freedesktop.DBus.ObjectManager",
            "GetManagedObjects",
            None,
            GLib.VariantType("(a{oa{sa{sv}}})"),
            Gio.DBusCallFlags.NONE,
            500,
            None,
        )
        objs = res.unpack()[0]
    except Exception:
        return False, None, []

    powered = False
    adapter_path = None
    devices = []
    for path, ifaces in objs.items():
        if "org.bluez.Adapter1" in ifaces and adapter_path is None:
            adapter_path = path
            powered = bool(ifaces["org.bluez.Adapter1"].get("Powered", False))
        if "org.bluez.Device1" in ifaces:
            d = ifaces["org.bluez.Device1"]
            name = d.get("Alias") or d.get("Name") or d.get("Address", "Unknown")
            bat = None
            if "org.bluez.Battery1" in ifaces:
                bat = ifaces["org.bluez.Battery1"].get("Percentage")
            devices.append({
                "path": path,
                "name": str(name),
                "address": str(d.get("Address", "")),
                "paired": bool(d.get("Paired", False)),
                "connected": bool(d.get("Connected", False)),
                "battery": bat,
            })
    devices.sort(key=lambda x: (not x["connected"], not x["paired"], x["name"].lower()))
    return powered, adapter_path, devices


def set_bluetooth_power(adapter_path: str, enabled: bool):
    bus = _sys_bus()
    if not bus or not adapter_path:
        return
    try:
        bus.call_sync(
            "org.bluez",
            adapter_path,
            "org.freedesktop.DBus.Properties",
            "Set",
            GLib.Variant("(ssv)", ("org.bluez.Adapter1", "Powered", GLib.Variant("b", enabled))),
            None,
            Gio.DBusCallFlags.NONE,
            500,
            None,
        )
    except Exception:
        pass


def bt_device_action_async(device_path: str, connect: bool, on_done=None):
    bus = _sys_bus()
    if not bus:
        return
    method = "Connect" if connect else "Disconnect"
    def _cb(conn, res, _user):
        ok = True
        try:
            conn.call_finish(res)
        except Exception:
            ok = False
        if on_done:
            GLib.idle_add(on_done, ok)
    bus.call(
        "org.bluez",
        device_path,
        "org.bluez.Device1",
        method,
        None,
        None,
        Gio.DBusCallFlags.NONE,
        8000,
        None,
        _cb,
        None,
    )


def get_volume_wpctl(target="@DEFAULT_AUDIO_SINK@"):
    if not shutil.which("wpctl"):
        return 50, False
    out = run_out(["wpctl", "get-volume", target], timeout=0.6)
    muted = "MUTED" in out
    try:
        pct = int(round(float(out.split()[1]) * 100))
    except Exception:
        pct = 50
    return max(0, min(100, pct)), muted


def get_dnd():
    if not shutil.which("swaync-client"):
        return False
    return run_out(["swaync-client", "-D"], timeout=0.5).lower() == "true"


def get_media():
    if not shutil.which("playerctl"):
        return None
    out = run_out(["playerctl", "metadata", "--format", "{{status}}\t{{title}}\t{{artist}}"], timeout=0.5)
    if not out or "\t" not in out:
        return None
    parts = out.split("\t", 2)
    status = parts[0]
    title = parts[1] if len(parts) > 1 and parts[1] else "Unknown title"
    artist = parts[2] if len(parts) > 2 and parts[2] else status
    return {"playing": status == "Playing", "title": title, "artist": artist}


def _displays_disconnected():
    # SOF can expose every HDMI sink even when no cable is plugged in.
    paths = [p for p in Path("/sys/class/drm").glob("card*-*/status")
             if not re.search(r"-(eDP|LVDS|DSI)-", p.parent.name)]
    try:
        return bool(paths) and all(p.read_text().strip() == "disconnected" for p in paths)
    except OSError:
        return False


def audio_outputs():
    """List usable sinks, keeping the selected device visible during hotplug."""
    import json
    try:
        sinks = json.loads(run_out(["pactl", "-f", "json", "list", "sinks"]))
    except ValueError:
        return []
    current = run_out(["pactl", "get-default-sink"])
    no_display = _displays_disconnected()
    outputs = []
    for sink in sinks:
        name = sink["name"]
        selected = name == current
        ports = sink.get("ports") or []
        if not selected and ports and all(
                port.get("availability") in ("no", "not available", "unavailable")
                for port in ports):
            continue
        label = sink.get("description") or name
        icon = ""
        if name.startswith("bluez"):
            icon = ""
        elif name.startswith("alsa_output.pci-"):
            hdmi = re.search(r"hdmi[ -]?(\d+)", name + " " + label, re.I)
            if hdmi:
                if no_display and not selected:
                    continue
                label = "Display Audio " + hdmi[1]
                icon = ""
            elif "headphone" in name.lower() or "headphone" in label.lower():
                label, icon = "Headphones", ""
            elif "speaker" in name.lower() or "speaker" in label.lower():
                label = "Speakers"
        outputs.append((name, label, icon, selected))
    return outputs


def select_output(name):
    """Set the default and route currently playing streams to it."""
    def pactl(*args):
        return subprocess.check_output(["pactl", *args], text=True, timeout=3,
                                       stderr=subprocess.DEVNULL)
    try:
        pactl("set-default-sink", name)
    except (OSError, subprocess.SubprocessError):
        return "Couldn’t switch output"
    try:
        streams = pactl("list", "short", "sink-inputs")
        for line in streams.splitlines():
            try:
                pactl("move-sink-input", line.split()[0], name)
            except subprocess.CalledProcessError:
                # Streams can end or be pinned to a specific device.
                continue
    except (OSError, subprocess.SubprocessError):
        return "Check playback in Sound Settings"
    return ""
