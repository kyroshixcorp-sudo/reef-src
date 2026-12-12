#!/bin/sh
# Virtual camera for Reef camera apps (Photo Booth): v4l2loopback /dev/video10 showing SMPTE colour bars.
# usage: virtual-camera.sh [start|stop]   (needs sudo for modprobe)
case "${1:-start}" in
start)
    [ -e /dev/video10 ] || sudo modprobe v4l2loopback devices=1 video_nr=10 card_label="Reef Test Camera" exclusive_caps=1
    pgrep -f "^ffmpeg .*smptebars" >/dev/null || {
        nohup nice -n 10 ffmpeg -loglevel error -re -f lavfi -i smptebars=size=1280x720:rate=30 -pix_fmt yuyv422 -f v4l2 /dev/video10 \
            >/tmp/virtual-camera.log 2>&1 &
        sleep 2
    }
    v4l2-ctl -d /dev/video10 --all 2>/dev/null | grep -m3 "Card type\|Width/Height\|Pixel Format" || ls -l /dev/video10
    ;;
stop)
    pkill -f "^ffmpeg .*smptebars"
    sudo modprobe -r v4l2loopback
    ;;
esac
