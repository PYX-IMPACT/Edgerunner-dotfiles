import QtQuick
import Quickshell
import Quickshell.Io

// Display: mode + scale per monitor, and backlight.
// Changes are written to ~/.config/hypr/monitors_override.lua and Hyprland is reloaded.
// hyprland.lua must load it at the very end:   pcall(require, "monitors_override")
// After applying there is a 12 s confirm window; do nothing and the old config comes back.
Item {
    id: page
    signal focusBack()

    property var mons: []
    property var expected: []
    property var prevCfg: []
    property string msg: ""
    property int countdown: 0
    property bool hasBright: false
    property real bright: 0.5
    readonly property var scales: [1, 1.25, 1.5, 1.75, 2]

    // ---------- reading monitors ----------
    function parseMons(raw) {
        try { page.mons = JSON.parse(raw) } catch (e) { page.mons = [] }
        if (page.expected.length > 0) page.checkApplied()
    }

    function checkApplied() {
        var ok = true
        for (var i = 0; i < expected.length; i++) {
            var e = expected[i], m = null
            for (var j = 0; j < mons.length; j++) if (mons[j].name === e.name) m = mons[j]
            if (!m || m.width !== e.w || m.height !== e.h || Math.abs(m.scale - e.scale) > 0.01) ok = false
        }
        expected = []
        if (ok) { msg = ""; countdown = 12 }
        else msg = "NOT APPLIED // ADD   pcall(require, \"monitors_override\")   TO THE END OF hyprland.lua"
    }

    // ---------- writing ----------
    function write(ents) {
        var lines = ["-- written by the settings app. delete this file to fall back to the values in hyprland.lua"]
        for (var i = 0; i < ents.length; i++) {
            var e = ents[i]
            lines.push('hl.monitor({ output = "' + e.name + '", mode = "' + e.mode + '", position = "' + e.x + 'x' + e.y + '", scale = ' + e.scale + ' })')
        }
        Quickshell.execDetached(["sh", "-c", 'printf "%s\\n" "$0" > "$1" && hyprctl reload', lines.join("\n"), Theme.monitorsFile])
    }

    function apply() {
        prevCfg = mons.map(m => ({ name: m.name, mode: m.width + "x" + m.height + "@" + Number(m.refreshRate).toFixed(2), x: m.x, y: m.y, scale: m.scale }))
        var ents = [], exp = []
        for (var i = 0; i < rep.count; i++) {
            var c = rep.itemAt(i)
            ents.push({ name: c.mon.name, mode: c.curMode, x: c.mon.x, y: c.mon.y, scale: c.curScale })
            var wh = c.curMode.split("@")[0].split("x")
            exp.push({ name: c.mon.name, w: parseInt(wh[0]), h: parseInt(wh[1]), scale: c.curScale })
        }
        expected = exp
        msg = "APPLYING ..."
        write(ents)
        recheckT.restart()
    }

    function revert() {
        countdown = 0
        msg = "REVERTED"
        write(prevCfg)
        recheckT.restart()
    }

    Timer { id: recheckT; interval: 2000; onTriggered: monP.running = true }
    Timer {
        id: cdT
        interval: 1000; repeat: true; running: page.countdown > 0
        onTriggered: { page.countdown--; if (page.countdown === 0) page.revert() }
    }

    Process {
        id: monP
        command: ["hyprctl", "-j", "monitors"]
        running: true
        stdout: StdioCollector { onStreamFinished: page.parseMons(text) }
    }
    Process {
        id: brP
        command: ["brightnessctl", "-m"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                var p = text.trim().split("\n")[0].split(",")
                if (p.length >= 4) { page.hasBright = true; page.bright = parseInt(p[3]) / 100 }
            }
        }
    }

    // ---------- one monitor ----------
    component MonitorCard: Item {
        id: card
        property var mon: ({})
        height: 126

        readonly property var modes: {
            var out = [], seen = {}
            var am = mon.availableModes || []
            for (var i = 0; i < am.length; i++) {
                var s = String(am[i]).replace(/Hz$/, "")
                if (!seen[s]) { seen[s] = true; out.push(s) }
            }
            return out
        }
        readonly property string curModeStr: mon.width + "x" + mon.height + "@" + Number(mon.refreshRate).toFixed(2)

        function findMode() {
            for (var i = 0; i < modes.length; i++) {
                var p = modes[i].split("@")
                if (p[0] === mon.width + "x" + mon.height && Math.abs(parseFloat(p[1]) - mon.refreshRate) < 0.5) return i
            }
            return 0
        }
        function nearestScale() {
            var best = 0
            for (var i = 0; i < page.scales.length; i++)
                if (Math.abs(page.scales[i] - mon.scale) < Math.abs(page.scales[best] - mon.scale)) best = i
            return best
        }

        property int modeIdx: findMode()
        property int scaleIdx: nearestScale()
        readonly property string curMode: modes.length > 0 ? modes[modeIdx] : curModeStr
        readonly property real curScale: page.scales[scaleIdx]

        CutFrame { anchors.fill: parent; cut: 14; lw: 1; stroke: Theme.dim; fill: Theme.panel }
        Rectangle { width: 4; height: parent.height; color: Theme.warn }

        Text {
            x: 18; y: 10
            text: String(card.mon.name).toUpperCase()
            color: Theme.cyan
            font.family: Theme.fontName; font.pixelSize: 17; font.bold: true; font.letterSpacing: 1
        }
        Text {
            anchors { right: parent.right; rightMargin: 24; top: parent.top; topMargin: 13 }
            width: card.width - 160
            horizontalAlignment: Text.AlignRight
            elide: Text.ElideRight
            text: card.mon.description ? String(card.mon.description).toUpperCase() : ""
            color: Theme.dim
            font.family: Theme.fontName; font.pixelSize: 10; font.bold: true
        }
        Stepper {
            x: 18; y: 44
            width: card.width - 18 - 24
            label: "MODE"
            value: card.curMode.split("@")[0] + "  @  " + parseFloat(card.curMode.split("@")[1]) + " HZ"
            onPrev: card.modeIdx = (card.modeIdx + card.modes.length - 1) % Math.max(1, card.modes.length)
            onNext: card.modeIdx = (card.modeIdx + 1) % Math.max(1, card.modes.length)
        }
        Stepper {
            x: 18; y: 82
            width: card.width - 18 - 24
            label: "SCALE"
            value: card.curScale.toFixed(2) + "x"
            onPrev: card.scaleIdx = (card.scaleIdx + page.scales.length - 1) % page.scales.length
            onNext: card.scaleIdx = (card.scaleIdx + 1) % page.scales.length
        }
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

            SectionLabel { width: col.width; label: "MONITORS" }
            Repeater {
                id: rep
                model: page.mons
                MonitorCard {
                    required property var modelData
                    width: col.width
                    mon: modelData
                }
            }
            Text {
                visible: page.mons.length === 0
                text: "NO MONITOR DATA // IS HYPRLAND RUNNING?"
                color: Theme.red
                font.family: Theme.fontName; font.pixelSize: 14; font.bold: true; font.letterSpacing: 1
            }
            Row {
                spacing: 16
                HudButton { label: "APPLY CONFIGURATION"; primary: true; enabled: page.mons.length > 0 && page.countdown === 0; onClicked: page.apply() }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: col.width - 220
                    wrapMode: Text.WordWrap
                    text: page.msg
                    color: Theme.warn
                    font.family: Theme.fontName; font.pixelSize: 12; font.bold: true; font.letterSpacing: 1
                }
            }

            Item { width: 1; height: 6 }

            SectionLabel { visible: page.hasBright; width: col.width; label: "BACKLIGHT" }
            Item {
                visible: page.hasBright
                width: col.width
                height: 40
                HudSlider {
                    width: parent.width - 70
                    anchors.verticalCenter: parent.verticalCenter
                    value: page.bright
                    onMoved: v => {
                        var vv = Math.max(0.05, v)
                        if (vv === page.bright) return
                        page.bright = vv
                        Quickshell.execDetached(["brightnessctl", "set", Math.round(vv * 100) + "%"])
                    }
                }
                Text {
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    text: Math.round(page.bright * 100) + "%"
                    color: Theme.cyan
                    font.family: Theme.fontName; font.pixelSize: 16; font.bold: true
                }
            }
        }
    }

    // ---------- confirm-or-revert overlay ----------
    Item {
        anchors.fill: parent
        visible: page.countdown > 0
        z: 10
        Rectangle { anchors.fill: parent; color: "#d012080a" }
        MouseArea { anchors.fill: parent }          // swallow clicks
        Item {
            anchors.centerIn: parent
            width: 440; height: 150
            CutFrame { anchors.fill: parent; cut: 18; lw: 1.5; fill: Theme.bg; stroke: Theme.coral }
            Text {
                x: 24; y: 18
                text: "KEEP THIS DISPLAY CONFIG?"
                color: Theme.cyan
                font.family: Theme.fontName; font.pixelSize: 20; font.bold: true; font.letterSpacing: 1
            }
            Text {
                x: 24; y: 52
                text: "AUTO-REVERT IN " + page.countdown + " S"
                color: Theme.warn
                font.family: Theme.fontName; font.pixelSize: 14; font.bold: true; font.letterSpacing: 2
            }
            Row {
                x: 24; y: 92
                spacing: 12
                HudButton { label: "KEEP"; primary: true; onClicked: { page.countdown = 0; page.msg = "CONFIG SAVED" } }
                HudButton { label: "REVERT NOW"; onClicked: page.revert() }
            }
        }
    }
}
