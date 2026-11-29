#!/bin/sh
# picker-launch — open the on-camera LUT picker.
# Trigger: double-press the TRASH button within 2 seconds (in shooting mode
# the trash key is a no-op, so this doesn't fight the camera UI).
# Change the trigger key: write an xinput keycode to /mnt/mmc/picker-key
# (see the samsung-nx-hacks wiki NX300-KeyBindings page for the codes).

KEY=$(cat /mnt/mmc/picker-key 2>/dev/null)
[ -n "$KEY" ] || KEY=91          # 91 = trash, keyboard1
LAST=0

xinput test keyboard1 2>/dev/null | while IFS= read -r line; do
    case "$line" in
    *"press $KEY "*|*"press $KEY")
        now=$(date +%s)
        if [ "$LAST" -gt 0 ] && [ $((now - LAST)) -le 2 ]; then
            LAST=0
            ( sleep 1
              export DISPLAY=:0 ELM_THEME=tizen-hd
              exec /mnt/mmc/lutpicker ) >> /mnt/mmc/picker.log 2>&1 &
        else
            LAST=$now
        fi
        ;;
    esac
done
