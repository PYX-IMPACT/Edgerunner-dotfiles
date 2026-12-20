import QtQuick

Item {
    id: b
    property string label: ""
    property bool primary: false
    signal clicked()

    implicitWidth: txt.implicitWidth + 36
    implicitHeight: 32
    opacity: enabled ? 1 : 0.4

    property bool hit: false
    Timer { id: hitT; interval: 55; onTriggered: b.hit = false }

    CutFrame {
        anchors.fill: parent
        cut: 10; lw: 1
        stroke: b.hit ? "#ffffff" : (area.containsMouse ? Theme.cyan : (b.primary ? Theme.warn : Theme.dim))
        fill: b.hit ? "#ff8a84" : (b.primary ? Theme.coral : (area.containsMouse ? Theme.maroon : Theme.panel))
    }
    Text {
        id: txt
        anchors.centerIn: parent
        text: b.label
        color: (b.primary || b.hit) ? Theme.ink : Theme.cyan
        font.family: Theme.fontName; font.pixelSize: 14; font.bold: true; font.letterSpacing: 1
    }
    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        onClicked: { b.hit = true; hitT.restart(); b.clicked() }
    }
}
