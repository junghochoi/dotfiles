"""Waybar layout indicator for Kanata's local JSON protocol."""
import json
import os
import select
import socket
import sys
import time
from pathlib import Path

LAYERS = {"coding": "Coding", "gaming": "Gaming", "basic": "Basic"}
NEXT_LAYER = {"coding": "gaming", "gaming": "basic", "basic": "coding"}


def show(state):
    label = LAYERS.get(state, "Offline")
    hint = "Click to switch to " + LAYERS[NEXT_LAYER[state]] if state in LAYERS else label
    if state in ("coding", "gaming"):
        hint += "\nCtrl + F12 toggles Coding and Gaming"
    if state == "off":
        hint = "Cannot reach Kanata"
    print(json.dumps({"text": "  " + label.ljust(6, "\u2007"), "class": state, "tooltip": hint}), flush=True)


def watch(server, clicks):
    layer = pending = None
    buffer = b""
    deadline = time.monotonic() + 2
    while True:
        timeout = max(0, deadline - time.monotonic()) if deadline else None
        ready, _, _ = select.select([server, clicks], [], [], timeout)
        if not ready:
            raise TimeoutError
        if server in ready:
            data = server.recv(4096)
            if not data:
                return
            buffer += data
            while b"\n" in buffer:
                line, buffer = buffer.split(b"\n", 1)
                event = json.loads(line)
                name = event.get("LayerChange", {}).get("new")
                if "CurrentLayerName" in event:
                    name = event["CurrentLayerName"]["name"]
                if name in LAYERS and (not pending or name == pending or "CurrentLayerName" in event):
                    if layer != name:
                        show(name)
                    layer, pending, deadline = name, None, None
        if clicks in ready:
            try:
                os.read(clicks, 4096)
            except BlockingIOError:
                continue
            if layer and not pending:
                pending = NEXT_LAYER[layer]
                deadline = time.monotonic() + 2
                for command in ({"ChangeLayer": {"new": pending}}, {"RequestCurrentLayerName": {}}):
                    server.sendall(json.dumps(command).encode() + b"\n")


def main():
    # One reader consumes each click even when Waybar runs on several displays.
    fifo = Path(os.environ["XDG_RUNTIME_DIR"]) / "waybar-kanata.fifo"
    try:
        os.mkfifo(fifo, 0o600)
    except FileExistsError:
        if not fifo.is_fifo():
            raise
    if sys.argv[1:] == ["cycle"]:
        with open(fifo, "wb", opener=lambda p, f: os.open(p, f | os.O_NONBLOCK)) as pipe:
            pipe.write(b"+")
        return
    clicks = os.open(fifo, os.O_RDWR | os.O_NONBLOCK)
    try:
        with socket.create_connection(("127.0.0.1", 58291), timeout=2) as server:
            watch(server, clicks)
    except (OSError, ValueError):
        pass
    finally:
        os.close(clicks)
    show("off")


if __name__ == "__main__":
    main()
