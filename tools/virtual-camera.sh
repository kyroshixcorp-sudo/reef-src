#!/bin/sh
# Virtual camera for Reef camera apps (Photo Booth): v4l2loopback /dev/video10 fed by ffmpeg.
# usage: virtual-camera.sh [start|stop]   (needs sudo for modprobe)
# Source: the still photo in CAMERA_IMAGE (default ~/Downloads/fietzfotos-autumn-10545288_1920.jpg when it exists,
# never part of a repository), else SMPTE colour bars. The feeder's pid and source are kept in $STATE; start restarts
# the feeder when the source changed; stop ends only that pid.
STATE=${XDG_RUNTIME_DIR:-/tmp}/reef-virtual-camera
DEFAULT_IMAGE=$HOME/Downloads/fietzfotos-autumn-10545288_1920.jpg
[ -z "${CAMERA_IMAGE+x}" ] && [ -f "$DEFAULT_IMAGE" ] && CAMERA_IMAGE=$DEFAULT_IMAGE
if [ -n "$CAMERA_IMAGE" ] && [ -f "$CAMERA_IMAGE" ]; then SOURCE=$CAMERA_IMAGE; else SOURCE=smptebars; fi
running() { [ -f "$STATE.pid" ] && kill -0 "$(cat "$STATE.pid")" 2>/dev/null; }
stop_feeder() { running && kill "$(cat "$STATE.pid")"; rm -f "$STATE.pid" "$STATE.source"; }
case "${1:-start}" in
start)
    [ -e /dev/video10 ] || sudo modprobe v4l2loopback devices=1 video_nr=10 card_label="Reef Test Camera" exclusive_caps=1
    if running && [ "$(cat "$STATE.source" 2>/dev/null)" != "$SOURCE" ]; then stop_feeder; sleep 1; fi
    if ! running; then
        if [ "$SOURCE" = smptebars ]; then
            set -- -re -f lavfi -i smptebars=size=1280x720:rate=30 -pix_fmt yuyv422
        else
            set -- -re -loop 1 -framerate 30 -i "$SOURCE" \
                -vf "scale=1280:720:force_original_aspect_ratio=increase,crop=1280:720,format=yuyv422"
        fi
        nohup nice -n 10 ffmpeg -loglevel error "$@" -f v4l2 /dev/video10 >/tmp/virtual-camera.log 2>&1 &
        echo $! > "$STATE.pid"; echo "$SOURCE" > "$STATE.source"
        sleep 2
    fi
    echo "virtual camera source: $SOURCE"
    v4l2-ctl -d /dev/video10 --all 2>/dev/null | grep -m3 "Card type\|Width/Height\|Pixel Format" || ls -l /dev/video10
    ;;
stop)
    stop_feeder
    sudo modprobe -r v4l2loopback
    ;;
esac
