import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire

// Audio: output volume changes play a short sound (sounds/vol.wav) once you stop moving the slider;
// every input has a TEST MIC button that records 3 s from that mic and plays it back.
Item {
    id: page
    signal focusBack()

    // bind every node so volume / mute are readable and writable
    PwObjectTracker { objects: Pipewire.nodes.values }

    readonly property var sinks:   Pipewire.nodes.values.filter(n => n.isSink && !n.isStream && n.audio)
    readonly property var sources: Pipewire.nodes.values.filter(n => !n.isSink && !n.isStream && n.audio)

    // ---------- output feedback sound ----------
    function bleep() { bleepT.restart() }
    Timer {
        id: bleepT
        interval: 160                       // wait until the slider stops moving
        onTriggered: Quickshell.execDetached(["sh", "-c",
            'pkill -x pw-play; pw-play "$0" || paplay "$0"', Theme.soundVol])
    }

    // ---------- mic test ----------
    property int testId: -1
    property string testPhase: ""           // "" | "rec" | "play"
    property int testLeft: 0

    function testMic(node) {
        if (testPhase !== "") return
        testId = node.id
        testPhase = "rec"
        testLeft = 3
        recP.command = ["sh", "-c",
            'rm -f /tmp/qs-mictest.wav; timeout -s INT 3 pw-record --target "$0" /tmp/qs-mictest.wav', node.name]
        recP.running = true
    }
    Process {
        id: recP
        onExited: { page.testPhase = "play"; playP.running = true }
    }
    Process {
        id: playP
        command: ["sh", "-c", 'pw-play /tmp/qs-mictest.wav || paplay /tmp/qs-mictest.wav']
        onExited: { page.testPhase = ""; page.testId = -1 }
    }
    Timer {
        interval: 1000; repeat: true; running: page.testPhase === "rec"
        onTriggered: if (page.testLeft > 0) page.testLeft--
    }

    component DeviceRow: Item {
        id: row
        property var node: null
        property bool isDefault: false
        property bool isSink: true
        readonly property real vol: node && node.audio ? node.audio.volume : 0
        readonly property bool muted: node && node.audio ? node.audio.muted : false
        readonly property bool testingThis: !isSink && node !== null && page.testId === node.id && page.testPhase !== ""
        readonly property real reserve: 20 + 56 + 100 + (isSink ? 0 : 112)
        height: 78

        CutFrame {
            anchors.fill: parent
            cut: 14; lw: 1
            stroke: row.testingThis ? Theme.warn : (row.isDefault ? Theme.cyan : Theme.dim)
            fill: Theme.panel
        }
        Rectangle { width: 4; height: parent.height; color: row.isDefault ? Theme.warn : "transparent" }

        Text {
            x: 18; y: 10
            width: row.width - 200
            elide: Text.ElideRight
            text: row.node ? (row.node.description || row.node.nickname || row.node.name) : ""
            color: Theme.cyan
            font.family: Theme.fontName; font.pixelSize: 17; font.bold: true; font.letterSpacing: 1
        }
        Text {
            visible: row.isDefault
            anchors { right: parent.right; rightMargin: 24; top: parent.top; topMargin: 12 }
            text: "ACTIVE ◥"
            color: Theme.warn
            font.family: Theme.fontName; font.pixelSize: 12; font.bold: true; font.letterSpacing: 2
        }
        HudButton {
            visible: !row.isDefault
            anchors { right: parent.right; rightMargin: 20; top: parent.top; topMargin: 8 }
            height: 28
            label: "SET DEFAULT"
            onClicked: Quickshell.execDetached(["wpctl", "set-default", String(row.node.id)])
        }

        HudSlider {
            x: 18; y: 46
            width: row.width - 18 - row.reserve
            tint: row.muted ? Theme.dim : Theme.cyan
            value: Math.min(1, row.vol)
            onMoved: v => {
                if (row.node && row.node.audio && v !== row.vol) {
                    row.node.audio.volume = v
                    if (row.isSink) page.bleep()
                }
            }
        }
        Text {
            x: row.width - row.reserve + 8
            y: 46
            width: 48
            height: 22
            verticalAlignment: Text.AlignVCenter
            text: Math.round(row.vol * 100) + "%"
            color: row.muted ? Theme.dim : Theme.cyan
            font.family: Theme.fontName; font.pixelSize: 15; font.bold: true
        }
        HudButton {
            visible: !row.isSink
            anchors { right: parent.right; rightMargin: 20 + 90 + 12; top: parent.top; topMargin: 42 }
            width: 100; height: 28
            primary: row.testingThis
            enabled: page.testPhase === ""
            label: row.testingThis ? (page.testPhase === "rec" ? "REC " + page.testLeft + "S" : "PLAYBACK") : "TEST MIC"
            onClicked: page.testMic(row.node)
        }
        HudButton {
            anchors { right: parent.right; rightMargin: 20; top: parent.top; topMargin: 42 }
            width: 90; height: 28
            primary: row.muted
            label: row.muted ? "MUTED" : "MUTE"
            onClicked: { if (row.node && row.node.audio) row.node.audio.muted = !row.node.audio.muted }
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

            SectionLabel { width: col.width; label: "OUTPUT // SINKS" }
            Repeater {
                model: page.sinks
                DeviceRow {
                    required property var modelData
                    width: col.width
                    node: modelData
                    isSink: true
                    isDefault: modelData === Pipewire.defaultAudioSink
                }
            }
            Text {
                visible: page.sinks.length === 0
                text: "NO OUTPUT DEVICES DETECTED"
                color: Theme.red
                font.family: Theme.fontName; font.pixelSize: 14; font.bold: true; font.letterSpacing: 1
            }

            Item { width: 1; height: 6 }

            SectionLabel { width: col.width; label: "INPUT // SOURCES" }
            Repeater {
                model: page.sources
                DeviceRow {
                    required property var modelData
                    width: col.width
                    node: modelData
                    isSink: false
                    isDefault: modelData === Pipewire.defaultAudioSource
                }
            }
            Text {
                visible: page.sources.length === 0
                text: "NO INPUT DEVICES DETECTED"
                color: Theme.red
                font.family: Theme.fontName; font.pixelSize: 14; font.bold: true; font.letterSpacing: 1
            }
            Text {
                width: col.width
                wrapMode: Text.WordWrap
                text: "TEST MIC RECORDS 3 SECONDS AND PLAYS IT BACK THROUGH THE DEFAULT OUTPUT."
                color: Theme.dim
                font.family: Theme.fontName; font.pixelSize: 11; font.bold: true; font.letterSpacing: 1
            }
        }
    }
}
