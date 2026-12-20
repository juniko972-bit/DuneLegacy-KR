#!/bin/bash
# PortMaster launcher (R36S / Trimui Smart Pro)
PORTDIR="$(cd "$(dirname "$0")" && pwd)"
GAMEDIR="$PORTDIR/dunelegacykr"
cd "$GAMEDIR" || exit 1
exec >"$GAMEDIR/launch.log" 2>&1
echo "Dune Legacy KR ARM64 $(date)"
uname -a
for candidate in "$PORTDIR/PortMaster" /opt/system/Tools/PortMaster /opt/tools/PortMaster /roms/ports/PortMaster /roms2/ports/PortMaster /mnt/SDCARD/Apps/PortMaster/PortMaster /mnt/SDCARD/Apps/PortMaster /mnt/SDCARD/PortMaster; do
    if [ -f "$candidate/control.txt" ]; then controlfolder="$candidate"; break; fi
done
if [ -n "${controlfolder:-}" ]; then
    source "$controlfolder/control.txt"
    if [ -f "$controlfolder/device_info.txt" ]; then source "$controlfolder/device_info.txt"; fi
    if declare -F get_controls >/dev/null; then get_controls; fi
fi
if [ ! -x "$GAMEDIR/dunelegacy" ]; then chmod +x "$GAMEDIR/dunelegacy" 2>/dev/null || true; fi
export LD_LIBRARY_PATH="$GAMEDIR/lib:${LD_LIBRARY_PATH:-}"
export XDG_CONFIG_HOME="$GAMEDIR/config"
export XDG_DATA_HOME="$GAMEDIR/config"
# Allow manual override before launch via platform.txt (R36S or TSP).
device="${DEVICE:-} ${CFW_NAME:-} ${DEVICE_NAME:-} $PORTDIR"
if [ -f "$GAMEDIR/platform.txt" ]; then device="$(cat "$GAMEDIR/platform.txt")"; fi
case "$device" in
    *[Tt]rimui*|*TSP*|*tsp*|*/mnt/SDCARD*) w=1280; h=720 ;;
    *) w=640; h=480 ;;
esac
config="$XDG_CONFIG_HOME/dunelegacy/Dune Legacy.ini"
mkdir -p "$(dirname "$config")"
if [ ! -f "$config" ]; then
    cat > "$config" <<INI
[General]
Language = ko
Play Intro = false
Player Name = Player
Scroll Speed = 50
Show Tutorial Hints = true
[Video]
Width = 640
Height = 480
Physical Width = $w
Physical Height = $h
Fullscreen = true
FrameLimit = true
Renderer = default
Typeface = DesertKR.otf
Preferred Zoom Level = 0
[Audio]
Music Type = adl
Play Music = true
Play SFX = true
INI
fi
# Optional system SDL override, especially for proprietary Mali driver stacks.
if [ -f "$GAMEDIR/use-system-sdl.txt" ]; then
    for sl in /usr/trimui/lib/libSDL2-2.0.so.0 /usr/lib/libSDL2-2.0.so.0 /usr/lib/aarch64-linux-gnu/libSDL2-2.0.so.0; do
        if [ -f "$sl" ]; then export LD_PRELOAD="$sl"; echo "Using system SDL: $sl"; break; fi
    done
fi
echo "Device: $device / resolution $w x $h"
echo "Video driver: ${SDL_VIDEODRIVER:-auto}"
if [ ! -f "$GAMEDIR/DUNE.PAK" ]; then echo "Missing original game data PAKs; copy files from your existing installation."; exit 2; fi
if [ -n "${GPTOKEYB:-}" ]; then
    case "$GPTOKEYB" in *gptokeyb2*) mapping=controls.gptk.ini ;; *) mapping=controls.gptk ;; esac
    $GPTOKEYB "dunelegacy" -c "$GAMEDIR/$mapping" &
    pad_pid=$!
fi
cleanup() {
    if [ -n "${pad_pid:-}" ]; then kill "$pad_pid" 2>/dev/null || true; fi
    if [ -n "${controlfolder:-}" ] && declare -F pm_finish >/dev/null; then pm_finish; fi
}
trap cleanup EXIT
./dunelegacy
rc=$?
echo "Exit code: $rc"
exit "$rc"
