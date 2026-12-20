import QtQuick
import Quickshell
import Quickshell.Io

// Effects: the FX switches from animations.lua (the FX = { ... } table at the top).
// They are edited in place and Hyprland is reloaded. The spark overlay is also started / stopped live.
Item {
    id: page
    signal focusBack()

    property bool sparks: false
    property bool glow: false
    property bool spin: false
    property bool dim: false

    readonly property var fxMap: ({ "sparks": "sparks", "spinning_border": "spin", "glow": "glow", "rofi_dim": "dim" })

    function parseFx(raw) {
        var lines = raw.split("\n")
        for (var i = 0; i < lines.length; i++) {
            var m = lines[i].match(/^\s*(sparks|spinning_border|glow|rofi_dim)\s*=\s*(true|false)/)
            if (m) page[page.fxMap[m[1]]] = (m[2] === "true")
        }
    }

    function setFx(key, v) {
        page[page.fxMap[key]] = v
        Quickshell.execDetached(["sh", "-c",
            "sed -i -E \"s/^([[:space:]]*" + key + "[[:space:]]*=[[:space:]]*)(true|false)/\\1" + v + "/\" \"$0\" && hyprctl reload",
            Theme.animFile])
        if (key === "sparks") {
            if (v) Quickshell.execDetached(["quickshell", "-c", "sparks"])
            else Quickshell.execDetached(["pkill", "-f", "(quickshell|qs) -c sparks$"])
            verifyT.restart()
        }
    }

    Component.onCompleted: { fxP.running = true; sparkP.running = true }

    Timer { id: verifyT; interval: 900; onTriggered: sparkP.running = true }

    Process {
        id: fxP
        command: ["sh", "-c",
            "grep -E '^[[:space:]]*(sparks|spinning_border|glow|rofi_dim)[[:space:]]*=[[:space:]]*(true|false)' \"$0\"",
            Theme.animFile]
        stdout: StdioCollector { onStreamFinished: page.parseFx(text) }
    }
    Process {
        id: sparkP
        command: ["pgrep", "-f", "(quickshell|qs) -c sparks$"]
        onExited: (code, status) => page.sparks = (code === 0)
    }

    Flickable {
        id: fl
        anchors.fill: parent
        clip: true
        contentHeight: col.implicitHeight
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: col
            width: fl.width - 10
            spacing: 10

            SectionLabel { width: col.width; label: "HYPRLAND FX" }
            HudToggle {
                width: col.width
                label: "RED SPARK OVERLAY"
                sub: "LIGHTNING + SPARKS ON OPEN / CLOSE / FLOAT"
                checked: page.sparks
                onToggled: v => page.setFx("sparks", v)
            }
            HudToggle {
                width: col.width
                label: "FOCUSED WINDOW GLOW"
                sub: "RED-HOT HALO AROUND THE ACTIVE WINDOW"
                checked: page.glow
                onToggled: v => page.setFx("glow", v)
            }
            HudToggle {
                width: col.width
                label: "SPINNING BORDER"
                sub: "ROTATING GRADIENT   //   COSTS GPU + BATTERY"
                checked: page.spin
                onToggled: v => page.setFx("spinning_border", v)
            }
            HudToggle {
                width: col.width
                label: "DIM BEHIND MENUS"
                sub: "DIMS EVERYTHING BEHIND SUPER+R AND SETTINGS"
                checked: page.dim
                onToggled: v => page.setFx("rofi_dim", v)
            }

            Text {
                width: col.width
                wrapMode: Text.WordWrap
                text: "FX SWITCHES ARE WRITTEN TO animations.lua AND HYPRLAND IS RELOADED."
                color: Theme.dim
                font.family: Theme.fontName; font.pixelSize: 11; font.bold: true; font.letterSpacing: 1
            }
        }
    }
}
