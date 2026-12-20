import QtQuick

// segmented bar like the launcher's scan bar. value is 0..1, snaps to whole blocks.
Item {
    id: s
    property real value: 0
    property int blocks: 20
    property color tint: Theme.cyan
    signal moved(real v)
    signal released()

    implicitHeight: 22
    implicitWidth: 300

    Rectangle {
        anchors.fill: parent
        color: Theme.panel; border.color: Theme.dim; border.width: 1
        Row {
            x: 2; y: 2; spacing: 2
            Repeater {
                model: s.blocks
                Rectangle {
                    required property int index
                    width: (s.width - 4 - (s.blocks - 1) * 2) / s.blocks
                    height: s.height - 4
                    color: index < Math.round(s.value * s.blocks) ? s.tint : "transparent"
                }
            }
        }
    }
    MouseArea {
        anchors.fill: parent
        function set(mx) {
            var v = Math.max(0, Math.min(1, (mx - 2) / (width - 4)))
            s.moved(Math.round(v * s.blocks) / s.blocks)
        }
        onPressed: mouse => set(mouse.x)
        onReleased: s.released()
        onPositionChanged: mouse => { if (pressed) set(mouse.x) }
    }
}
