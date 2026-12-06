#!/bin/bash
# Steam launch wrapper for Home Design 3D (app 420000).
# Steam's default command runs SMFlows.HD3DHost.exe (WPF + WinRT), which does
# not work under Wine. This swaps the target for the native Qt engine and
# leaves everything else (Proton, env, Steam client) untouched.
args=("$@")
found=0
for i in "${!args[@]}"; do
    if [[ "${args[$i]}" == *"SMFlows.HD3DHost.exe"* ]]; then
        args[$i]="${args[$i]//SMFlows.HD3DHost.exe/HomeDesign3D.exe}"
        found=1
    fi
done
if [[ $found -eq 0 ]]; then
    echo "hd3d-launch: host exe not found in: $*" >&2
fi
# Intel HD 6000 lacks Vulkan 1.3 features DXVK needs; wined3d runs on OpenGL.
export PROTON_USE_WINED3D=1
export QTWEBENGINE_REMOTE_DEBUGGING=9222
# Qt Quick's threaded render loop stretches UI animations on this Wine/wined3d
# setup (clicks are handled fast, but menu transitions take seconds). The basic
# loop drives animations from the GUI event loop instead.
export QSG_RENDER_LOOP=basic
# Keep the engine's stdout/stderr (QML console.log, warnings) in a log file so
# QML problems can be diagnosed without running Steam from a terminal.
LOG_DIR="$HOME/Documents/hd3d-logs"
mkdir -p "$LOG_DIR"
exec "${args[@]}" > "$LOG_DIR/game.log" 2>&1
