#!/bin/sh
pidfile="${XDG_RUNTIME_DIR:-/tmp}/rice-control-center.pid"
if [ -r "$pidfile" ]; then
    read -r pid < "$pidfile"
    case "$pid" in
        ''|*[!0-9]*) ;;
        *)
            if [ -r "/proc/$pid/comm" ]; then
                read -r comm < "/proc/$pid/comm"
                [ "$comm" = "control-center." ] && kill -USR1 "$pid" 2>/dev/null && exit 0
            fi
            ;;
    esac
fi
exec "${0%/*}/control-center.py" "$@"
