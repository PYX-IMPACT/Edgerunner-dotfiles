import QtQuick

// LABEL  [<]  value  [>]
Item {
    id: s
    property string label: ""
    property string value: ""
    signal prev()
    signal next()

    implicitHeight: 30

    Text {
        id: lbl
        width: 70
        anchors.verticalCenter: parent.verticalCenter
        text: s.label
        color: Theme.dim
        font.family: Theme.fontName; font.pixelSize: 12; font.bold: true; font.letterSpacing: 2
    }
    HudButton { x: 70; width: 34; height: 30; label: "◀"; onClicked: s.prev() }
    Text {
        x: 70 + 34 + 8
        width: s.width - (70 + 34 * 2 + 16)
        anchors.verticalCenter: parent.verticalCenter
        horizontalAlignment: Text.AlignHCenter
        text: s.value
        color: Theme.cyan
        font.family: Theme.fontName; font.pixelSize: 16; font.bold: true; font.letterSpacing: 1
    }
    HudButton { anchors.right: parent.right; width: 34; height: 30; label: "▶"; onClicked: s.next() }
}
