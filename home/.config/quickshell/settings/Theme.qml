// Theme.qml - shared palette + the few paths you may want to change.
// Palette values are the same ones the launcher uses, so everything reads as one system.
pragma Singleton
import QtQuick
import Quickshell

Singleton {
    readonly property color bg:     "#f012080a"
    readonly property color maroon: "#2a0c10"
    readonly property color panel:  "#0f262b"
    readonly property color coral:  "#c84c48"
    readonly property color dim:    "#7a2a2c"
    readonly property color cyan:   "#6ee7e7"
    readonly property color ink:    "#12080a"
    readonly property color warn:   "#fcee09"
    readonly property color red:    "#ff3b4e"
    readonly property string fontName: "Rajdhani"

    readonly property string home: Quickshell.env("HOME")

    // ---- things you may need to change ----
    // process name of your wallpaper (pgrep -x NAME / pkill -x NAME) and how to start it again (your wall script runs swaybg)
    readonly property string wallProc: "swaybg"
    readonly property var wallStart: [home + "/commands/wall"]
    // wallpaper picker starts here; wall copies the chosen image to wallCurrent
    readonly property string wallDir: home + "/Pictures"
    readonly property string wallCurrent: home + "/Pictures/Current.jpg"
    // short feedback sound for output volume changes (cut from 34s-36s of the Cyberpunk SFX mp3)
    readonly property string soundVol: home + "/.config/quickshell/settings/sounds/vol.wav"
    // the FX switches live at the top of this file
    readonly property string animFile: home + "/.config/hypr/animations.lua"
    // written by the DISPLAY page, loaded from the end of hyprland.lua
    readonly property string monitorsFile: home + "/.config/hypr/monitors_override.lua"
}
