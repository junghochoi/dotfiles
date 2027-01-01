#!/usr/bin/env bash
# Keep the address in sync with kanata.service.
client=(kanata msg --port 127.0.0.1:58291 --timeout-ms 1000)
case "$("${client[@]}" current-layer 2>/dev/null)" in
    coding) label=Coding; state=coding; next=gaming ;;
    gaming) label=Gaming; state=gaming; next=basic ;;
    basic) label=Basic; state=basic; next=coding ;;
    *)
        echo '{"text":"KB ?","class":"off","tooltip":"Cannot read Kanata layout. Check kanata.service."}'
        exit 0 ;;
esac

if [[ ${1:-} == cycle ]]; then
    "${client[@]}" change-layer "$next" || notify-send Kanata 'Could not switch layouts'
else
    printf '{"text":"%s","class":"%s","tooltip":"Kanata · %s\\nClick to cycle layouts"}\n' "$label" "$state" "$label"
fi
