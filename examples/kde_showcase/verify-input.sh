#!/usr/bin/env bash
# Replay pointer events through XWayland on the current desktop. The native app
# can run under Wayland; xdotool requires its test window to be on XWayland.
set -euo pipefail
gallery_args=()
case $# in
    2) gallery=$1; out=$2 ;;
    3) gallery=$1; gallery_args=(--assets "$2"); out=$3 ;;
    *) echo "Usage: $0 GALLERY_BINARY [ICON_DIRECTORY] OUTPUT_DIRECTORY" >&2; exit 2 ;;
esac
mkdir -p "$out"
export SDL_VIDEODRIVER=x11
pid=
held_button=
cleanup() {
    if [[ -n "$held_button" ]]; then
        xdotool mouseup "$held_button" 2>/dev/null || :
        held_button=
    fi
    if [[ -n "$pid" ]]; then
        kill "$pid" 2>/dev/null || :
        wait "$pid" 2>/dev/null || :
    fi
}
trap cleanup EXIT

start() {
    "$gallery" "${gallery_args[@]}" --sdl --trace-input "$@" >"$log" 2>&1 &
    pid=$!
    window=$(timeout 12 xdotool search --sync --all --onlyvisible --pid "$pid" --name '^Sati KDE Widget Showcase$')
    xdotool windowactivate --sync "$window"
    # Give SDL its first presentation before sending a pointer event.
    sleep .45
    xdotool getwindowgeometry "$window" | grep -F 'Geometry: 1010x690'
}

geometry() {
    read -r _ _ left top width height < <(grep -m1 "^bounds $1 " "$log")
}
at() {
    xdotool mousemove --window "$window" "$((left+$1))" "$((top+$2))"
}

mark_log() {
    log_start=$(wc -l <"$log")
}

expect_event() {
    local expected=$1 attempt
    for ((attempt=0; attempt<100; attempt++)); do
        if tail -n "+$((log_start+1))" "$log" | grep -Fx "$expected" >/dev/null; then
            return
        fi
        kill -0 "$pid" 2>/dev/null || break
        sleep .03
    done
    printf 'Missing new event: %s (%s)\n' "$expected" "$log" >&2
    tail -n "+$((log_start+1))" "$log" >&2
    return 1
}

log="$out/controls.log"
start
geometry Slider
at 203 10
mark_log
held_button=1
xdotool mousedown 1
expect_event 'slider value=52'
expect_event 'slider value=100'
xdotool mouseup 1
held_button=
at 332 10
held_button=1
xdotool mousedown 1
sleep .07
mark_log
at 172 10
expect_event 'slider value=51'
xdotool mouseup 1
held_button=
import -window "$window" "$out/slider.png"

mark_log
at 171 10
held_button=2
xdotool mousedown 2
expect_event 'slider value=50'
mark_log
at "$((width-1))" 10
expect_event 'slider value=100'
mark_log
at -30 10
expect_event 'slider value=0'
mark_log
at 107 10
expect_event 'slider value=30'
at 107 30
xdotool mouseup 2
held_button=
at 203 10
sleep .12
# The Qt Breeze fixture at the same 344 px width gives these values in order.
printf 'slider value=%s\n' 52 62 72 82 92 100 51 50 100 0 30 | diff -u - <(grep '^slider value=' "$log")
mark_log
xdotool key End
expect_event 'slider value=100'

geometry Dial
for point in '99 50' '50 1' '1 50' '50 99' '50 50'; do
    read -r x y <<< "$point"
    at "$x" "$y"
    xdotool click 1
    sleep .12
done
# At the bottom gap Qt clamps to opposite endpoints on either side of center.
mark_log
at "$((width/2-5))" "$((height-1))"
held_button=1
xdotool mousedown 1
expect_event 'dial value=0'
mark_log
at "$((width/2+5))" "$((height-1))"
expect_event 'dial value=100'
mark_log
at "$((width/2-5))" "$((height-1))"
expect_event 'dial value=0'
xdotool mouseup 1
held_button=
printf 'dial value=%s\n' 20 27 20 13 20 0 100 0 >"$out/dial-reference.log"
grep '^dial value=' "$log" | diff -u "$out/dial-reference.log" -

geometry Time
at 8 16
xdotool click 1
sleep .08
xdotool key Up
sleep .08
xdotool key ctrl+Right Down
sleep .08
xdotool key ctrl+Right Up
sleep .08
grep -Fx 'time value=10:30 AM' "$log"
grep -Fx 'time value=10:29 AM' "$log"
grep -Fx 'time value=10:29 PM' "$log"

geometry Shortcut
at 40 16
xdotool click 1
sleep .12
xdotool key ctrl+j
sleep .15
grep -Fx 'shortcut pending=true value=Ctrl+J' "$log"
xdotool key ctrl+shift+f
sleep .15
grep -Fx 'shortcut pending=true value=Ctrl+J, Ctrl+Shift+F' "$log"
import -window "$window" "$out/shortcut-pending.png"
sleep 1.05
grep -Fx 'shortcut pending=false value=Ctrl+J, Ctrl+Shift+F' "$log"
import -window "$window" "$out/shortcut-finished.png"

xdotool mousemove --window "$window" 680 125 click 1
sleep .13
xdotool type --delay 45 "Breeze"
sleep .12
sleep .12
grep -Fx 'name value=Breeze' "$log"
xdotool mousemove --window "$window" 984 125 click 1
sleep .12
grep -Fx 'name value=' "$log"

xdotool mousemove --window "$window" 680 163 click 1
sleep .13
xdotool key ctrl+a
xdotool type --delay 45 "Travel"
sleep .12
xdotool key Return
sleep .12
grep -Fx 'combo accepted=Travel' "$log"
xdotool mousemove --window "$window" 984 163 click 1
sleep .15
import -window "$window" "$out/combo-choices.png"
xdotool key Escape
sleep .12

geometry Date
at "$((width-10))" 16
xdotool click 1
sleep .18
import -window "$window" "$out/calendar-open.png"
at 145 46
xdotool click 1
sleep .18
import -window "$window" "$out/calendar-months.png"
at 138 137
xdotool click 1
sleep .18
at 223 46
xdotool click 1
sleep .18
xdotool key ctrl+a
xdotool type --delay 45 2031
sleep .12
xdotool key Return
sleep .18
at 318 108
xdotool click 1
sleep .15
grep -Fx 'date value=3/1/31' "$log"
import -window "$window" "$out/calendar-chosen.png"

at "$((width-10))" 16
xdotool click 1
sleep .15
xdotool key Right
sleep .15
grep -Fx 'date value=3/2/31' "$log"
xdotool key Escape
sleep .15
test "$(grep -cFx 'date value=3/1/31' "$log")" = 2
cleanup
pid=

log="$out/tabs.log"
start --layouts
import -window "$window" "$out/tabs-before.png"
geometry Tabs
at 120 15
xdotool mousedown 1
sleep .12
grep -Fx 'tabs selected=2 order=1,2,3 moved=false' "$log"
at 127 15
sleep .12
if grep -Fq 'moved=true' "$log"; then
    xdotool mouseup 1
    echo 'A sub-threshold move unexpectedly reordered tabs.' >&2
    exit 1
fi
for x in 132 138 152 164 194 214 234; do
    at "$x" 15
    sleep .03
done
grep -Fx 'tabs selected=2 order=1,3,2 moved=true' "$log"
sleep .12
import -window "$window" "$out/tabs-mid-drag.png"
xdotool mouseup 1
sleep .30
import -window "$window" "$out/tabs-reordered.png"
xdotool key Left
sleep .12
grep -Fx 'tabs selected=3 order=1,3,2 moved=false' "$log"
xdotool mousemove --window "$window" 142 125 click 1
sleep .16
grep -Fx 'scroll item=1 checked=true' "$log"
xdotool click --repeat 8 --delay 25 5
sleep .16
import -window "$window" "$out/layout-scroll.png"
xdotool mousemove --window "$window" 166 90 click 1
sleep .16
xdotool mousemove --window "$window" 173 141 click 1
sleep .16
grep -Fx 'layout section=1' "$log"
xdotool key Down
sleep .16
grep -Fx 'layout section=2' "$log"

cleanup
pid=

log="$out/dialogs.log"
start --dialogs
click_at() {
    xdotool mousemove --window "$window" "$1" "$2" click 1
    sleep .17
}

find_dialog() {
    child=$(timeout 8 xdotool search --sync --all --onlyvisible --pid "$pid" --name "$1")
    sleep .20
    xdotool getwindowgeometry "$child" | grep -F "Geometry: $2"
    xprop -id "$child" WM_TRANSIENT_FOR | grep -Fi "$(printf '0x%x' "$window")"
    xprop -id "$child" _NET_WM_STATE | grep -F '_NET_WM_STATE_MODAL'
}

click_dialog() {
    xdotool mousemove --window "$child" "$1" "$2" click 1
    sleep .17
}

click_at 270 246
find_dialog '^Enter title$' 200x116
import -window "$child" "$out/title-open.png"
parent_before=$(xdotool getwindowgeometry --shell "$window")
child_before=$(xdotool getwindowgeometry --shell "$child")
xdotool windowmove "$child" 120 430
sleep .15
test "$parent_before" = "$(xdotool getwindowgeometry --shell "$window")"
test "$child_before" != "$(xdotool getwindowgeometry --shell "$child")"
xdotool windowsize "$child" 280 160
sleep .15
xdotool getwindowgeometry "$child" | grep -F 'Geometry: 280x116'
click_at 270 166
test "$(xdotool getwindowfocus)" = "$child"
if grep -qFx 'dialog opened=Color' "$log"; then exit 1; fi
xdotool type --delay 45 "Breeze title"
sleep .12
xdotool key Return
sleep .15
grep -Fx 'dialog result=Breeze title' "$log"
test "$(xdotool getwindowfocus)" = "$window"

click_at 270 246
find_dialog '^Enter title$' 200x116
xdotool key Alt+F4
sleep .15
test "$(grep -c '^dialog result=' "$log")" = 1
test "$(grep -cFx 'dialog closed=Title' "$log")" = 2

click_at 270 166
grep -Fx 'color initial=#95979a' "$log"
find_dialog '^Choose color$' 546x450
import -window "$child" "$out/color-open.png"
click_dialog 25 45
click_dialog 405 416
grep -Fx 'dialog result=#000000' "$log"

click_at 270 206
find_dialog '^Choose font$' 500x360
import -window "$child" "$out/font-open.png"
xdotool windowsize "$child" 720 510
sleep .17
xdotool getwindowgeometry "$child" | grep -F 'Geometry: 720x510'
import -window "$child" "$out/font-wide.png"
xdotool windowsize "$child" 300 300
sleep .17
xdotool getwindowgeometry "$child" | grep -F 'Geometry: 353x351'
import -window "$child" "$out/font-minimum.png"
xdotool windowsize "$child" 500 360
sleep .17
click_dialog 265 247
xdotool type Z
sleep .12
grep -Fx 'font sample=ZAaBbYyZz' "$log"
click_dialog 477 247
xdotool type Q
sleep .12
grep -Fx 'font sample=ZAaBbYyZzQ' "$log"
click_dialog 28 207
click_dialog 28 235
import -window "$child" "$out/font-effects.png"
click_dialog 440 44
xdotool key Down
sleep .12
grep -Fx 'font size=11' "$log"
import -window "$child" "$out/font-size-step.png"
xdotool key ctrl+a
xdotool type --delay 45 18
sleep .12
xdotool key Return
sleep .17
grep -Fx 'dialog result=Noto Sans, 18 pt' "$log"

click_at 270 206
find_dialog '^Choose font$' 500x360
click_dialog 440 44
xdotool key ctrl+a
xdotool type --delay 45 72
sleep .15
grep -Fx 'font size=72' "$log"
import -window "$child" "$out/font-72pt.png"
xdotool key Escape
sleep .15
test "$(grep -cFx 'dialog closed=Font' "$log")" = 2
test "$(grep -c '^dialog result=' "$log")" = 3

click_at 270 287
find_dialog '^Keep draft[?]$' 254x124
import -window "$child" "$out/question-open.png"
xdotool key Escape
sleep .15
grep -Fx 'dialog result=Draft discarded' "$log"

cleanup
pid=

log="$out/editors.log"
start --editors
import -window "$window" "$out/editor-initial.png"
click_at 550 177
xdotool key ctrl+End
mark_log
xdotool type X
expect_event 'rich text bytes=97'
mark_log
click_at 642 127
expect_event 'rich text bytes=96'
import -window "$window" "$out/editor-after-undo.png"
mark_log
xdotool key ctrl+End Return
expect_event 'rich blocks=5 bullets=3'
mark_log
xdotool key BackSpace
expect_event 'rich blocks=5 bullets=2'
mark_log
xdotool key ctrl+z
expect_event 'rich blocks=5 bullets=3'
mark_log
xdotool key ctrl+shift+z
expect_event 'rich blocks=5 bullets=2'
mark_log
xdotool key BackSpace
expect_event 'rich blocks=4 bullets=2'
mark_log
xdotool key ctrl+a ctrl+c ctrl+End Return Return ctrl+v
expect_event 'rich text bytes=193'
expect_event 'rich blocks=8 bullets=4'
mark_log
xdotool key ctrl+z ctrl+z ctrl+z
expect_event 'rich text bytes=96'
expect_event 'rich blocks=4 bullets=2'
mark_log
xdotool key ctrl+a
expect_event 'rich selection=0:96'
mark_log
click_at 560 127
expect_event 'rich bold toggled'
click_at 642 127
geometry Editor_Split
at 0 200
xdotool mousedown 1
sleep .10
at 320 200
sleep .18
xdotool mouseup 1
grep -Fx 'editor split=709' "$log"
import -window "$window" "$out/editor-narrow.png"
mark_log
click_at 885 291
expect_event 'rich caret=71'

cleanup
pid=

log="$out/views.log"
start --views
click_at 480 90
grep -Fx 'table order=Cover.png,Guide.md,main.cpp,Notes.md,pages.cpp,pages.h,Photo.png,Preview.png,Release.md' "$log"
click_at 810 90
grep -Fx 'table order=main.cpp,pages.cpp,pages.h,Guide.md,Notes.md,Release.md,Cover.png,Photo.png,Preview.png' "$log"
click_at 810 90
grep -Fx 'table order=Cover.png,Photo.png,Preview.png,Guide.md,Notes.md,Release.md,main.cpp,pages.cpp,pages.h' "$log"
import -window "$window" "$out/views-type-sort.png"

cleanup
pid=

log="$out/kde-widgets.log"
start --kde-widgets
click_at 292 375
grep -Fx 'indicator running=true' "$log"
import -window "$window" "$out/kde-running.png"
click_at 292 375
grep -Fx 'indicator running=false' "$log"
click_at 543 210
import -window "$window" "$out/kde-date-popup.png"
click_at 283 527
tomorrow=$(date --date=tomorrow '+%-m/%-d/%Y')
grep -Fx "date combo=$tomorrow" "$log"
click_at 397 210
xdotool key Down
sleep .15
grep -Fx "date combo=$(date '+%-m/%-d/%Y')" "$log"
xdotool key Up
sleep .15
test "$(grep -cFx "date combo=$tomorrow" "$log")" = 2
click_at 380 172
find_dialog '^Choose color$' 546x450
click_dialog 25 45
click_dialog 405 416
grep -Fx 'color button=#000000' "$log"
import -window "$window" "$out/kde-color-chosen.png"

click_at 620 167
xdotool type --delay 45 "Archive"
sleep .15
xdotool key Return
sleep .15
grep -Fx 'items added=Archive' "$log"
click_at 650 202
click_at 950 325
grep -Fx 'items moved=Archive row=1' "$log"
click_at 943 247
grep -Fx 'items removed=Archive' "$log"
click_at 650 226
click_at 620 167
xdotool key ctrl+a
xdotool type --delay 45 "Renamed"
sleep .15
grep -Fx 'items renamed=Renamed row=1' "$log"

cleanup
pid=

log="$out/navigation.log"
start --views
click_at 44 48
search_case() {
    mark_log
    xdotool key ctrl+a
    xdotool type "$1"
    expect_event "$2"
}
search_case Increment 'search query="increment" visible=bit_set[Page]{Controls} page=Controls'
search_case Shared 'search query="shared" visible=bit_set[Page]{Controls} page=Controls'
import -window "$window" "$out/search-combo.png"
search_case Name 'search query="name" visible=bit_set[Page]{Layouts} page=Layouts'
import -window "$window" "$out/search-hidden-tab.png"
search_case EdItOrS 'search query="editors" visible=bit_set[Page]{Editors} page=Editors'
search_case xyzzy 'search query="xyzzy" visible=bit_set[Page]{} page=Editors'
mark_log
click_at 104 48
expect_event 'search query="" visible=bit_set[Page]{Controls, Editors, Views, Dialogs, Layouts, KDE_Widgets} page=Editors'
mark_log
click_at 51 12
import -window "$window" "$out/view-menu.png"
if tail -n "+$((log_start+1))" "$log" | grep -F 'menu chosen='; then
    echo 'View must open the menu without toggling the Inspector' >&2
    exit 1
fi
xdotool key Down Return
expect_event 'menu chosen=Inspector inspector=true'
mark_log
xdotool key alt+g
expect_event 'menu opened=Go'
mark_log
xdotool key Return
expect_event 'menu chosen=Controls inspector=true'
import -window "$window" "$out/inspector.png"
mark_log
click_at 995 36
expect_event 'inspector closed'
mark_log
xdotool key alt+g
expect_event 'menu opened=Go'
xdotool key Escape
click_at 51 12
xdotool key Down Return
expect_event 'menu chosen=Inspector inspector=true'
