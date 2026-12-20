import QtQuick

// one setting row with a hard OFF | ON switch. It never flips itself: bind `checked` to real state
// and react to toggled(value).
Item {
    id: t
    property string label: ""
    property string sub: ""
    property bool checked: false
    signal toggled(bool value)

    implicitHeight: 58

    property bool hit: false
    Timer { id: hitT; interval: 55; onTriggered: t.hit = false }

    CutFrame {
        anchors.fill: parent
        cut: 14; lw: 1
        stroke: t.hit ? "#ffffff" : (area.containsMouse ? Theme.cyan : Theme.dim)
        fill: t.hit ? "#ff8a84" : (area.containsMouse ? Theme.maroon : Theme.panel)
    }
    Rectangle { width: 4; height: parent.height; color: t.checked ? Theme.warn : "transparent" }

    Column {
        x: 18
        anchors.verticalCenter: parent.verticalCenter
        spacing: 2
        Text {
            text: t.label
            color: t.hit ? Theme.ink : Theme.cyan
            font.family: Theme.fontName; font.pixelSize: 17; font.bold: true; font.letterSpacing: 1
        }
        Text {
            text: t.sub
            color: t.hit ? Theme.maroon : Theme.dim
            font.family: Theme.fontName; font.pixelSize: 11; font.bold: true
        }
    }

    Row {
        anchors { right: parent.right; rightMargin: 24; verticalCenter: parent.verticalCenter }
        Rectangle {
            width: 48; height: 26
            color: t.checked ? "transparent" : Theme.coral
            border.color: Theme.dim; border.width: 1
            Text {
                anchors.centerIn: parent; text: "OFF"
                color: t.checked ? Theme.dim : Theme.ink
                font.family: Theme.fontName; font.pixelSize: 13; font.bold: true; font.letterSpacing: 1
            }
        }
        Rectangle {
            width: 48; height: 26
            color: t.checked ? Theme.cyan : "transparent"
            border.color: Theme.dim; border.width: 1
            Text {
                anchors.centerIn: parent; text: "ON"
                color: t.checked ? Theme.ink : Theme.dim
                font.family: Theme.fontName; font.pixelSize: 13; font.bold: true; font.letterSpacing: 1
            }
        }
    }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        onClicked: { t.hit = true; hitT.restart(); t.toggled(!t.checked) }
    }
}
