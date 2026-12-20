import QtQuick

Item {
    id: s
    property string label: ""
    height: 24

    Rectangle { width: 4; height: 16; color: Theme.warn; anchors.verticalCenter: parent.verticalCenter }
    Text {
        id: t
        x: 14
        anchors.verticalCenter: parent.verticalCenter
        text: s.label
        color: Theme.cyan
        font.family: Theme.fontName; font.pixelSize: 14; font.bold: true; font.letterSpacing: 2
    }
    Rectangle {
        x: t.x + t.width + 12
        width: Math.max(0, s.width - (t.x + t.width + 12))
        height: 1
        anchors.verticalCenter: parent.verticalCenter
        color: Theme.dim
    }
}
