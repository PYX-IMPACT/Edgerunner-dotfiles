import QtQuick

Item {
    id: n
    property string code: "01"
    property string label: ""
    property bool current: false
    signal clicked()

    height: 46

    property bool hit: false
    Timer { id: hitT; interval: 55; onTriggered: n.hit = false }

    CutFrame {
        anchors.fill: parent
        cut: 14; lw: 1
        stroke: n.hit ? "#ffffff" : (n.current ? Theme.cyan : (area.containsMouse ? Theme.coral : Theme.dim))
        fill: n.hit ? "#ff8a84" : (n.current ? Theme.coral : (area.containsMouse ? Theme.maroon : Theme.panel))
    }
    Rectangle { visible: n.current; width: 4; height: parent.height; color: Theme.warn }

    Row {
        anchors { fill: parent; leftMargin: 16; rightMargin: 14 }
        spacing: 10
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: n.code
            color: n.current ? Theme.maroon : Theme.dim
            font.family: Theme.fontName; font.pixelSize: 10; font.bold: true
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: n.label
            color: (n.current || n.hit) ? Theme.ink : Theme.cyan
            font.family: Theme.fontName; font.pixelSize: 17; font.bold: true; font.letterSpacing: 1
        }
    }
    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        onClicked: { n.hit = true; hitT.restart(); n.clicked() }
    }
}
