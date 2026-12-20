// Settings panel. Save as ~/.config/quickshell/settings/shell.qml (next to the other files in this folder).
// Open / close:   qs -c settings ipc call settings toggle
// Jump to a page: qs -c settings ipc call settings goto 3      (1 display, 2 network, 3 audio, 4 wallpaper, 5 effects)
// Keys: 1-5 or Up/Down/Tab = page, Esc = close.
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick

PanelWindow {
    id: win
    visible: false
    color: "transparent"
    implicitWidth: 960
    implicitHeight: 620
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "settings"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: (visible && !closing) ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    // motion state (same stepped wipe as the launcher)
    property real reveal: 0
    property bool closing: false
    property int page: 0
    readonly property int openDelay: 140
    readonly property int steps: 7

    readonly property var pages: [
        { code: "01", name: "DISPLAY", sub: "DISP//CFG",  file: "PageDisplay.qml" },
        { code: "02", name: "NETWORK", sub: "NET//LINK",  file: "PageNetwork.qml" },
        { code: "03", name: "AUDIO",   sub: "AUDIO//BUS", file: "PageAudio.qml" },
        { code: "04", name: "WALLPAPER", sub: "WALL//IMG", file: "PageWallpaper.qml" },
        { code: "05", name: "EFFECTS", sub: "FX//CORE",   file: "PageEffects.qml" }
    ]

    function close() {
        if (!visible || closing) return
        closing = true
        openAnim.stop()
        Quickshell.execDetached(["qs", "-c", "sparks", "ipc", "call", "sparks", "menuclose"])   // same close spark as the launcher
        closeAnim.restart()
    }

    onVisibleChanged: if (visible) {
        closing = false
        reveal = 0
        root.opacity = 1
        keys.forceActiveFocus()
        openAnim.restart()
    }
    onPageChanged: flick.restart()

    IpcHandler {
        target: "settings"
        function toggle(): void {
            if (win.closing) return
            if (win.visible) win.close(); else win.visible = true
        }
        function goto(n: int): void {
            if (n >= 1 && n <= win.pages.length) win.page = n - 1
            if (!win.visible && !win.closing) win.visible = true
        }
    }

    Item {
        id: stage
        width: win.width
        height: Math.round(win.reveal * win.steps) / win.steps * win.height
        clip: true

        Item {
            id: root
            width: win.width
            height: win.height

            SequentialAnimation {
                id: openAnim
                PauseAnimation { duration: win.openDelay }
                ScriptAction { script: { title.run(); hdr.run() } }
                NumberAnimation { target: win;  property: "reveal";  to: 1;   duration: 140 }
                NumberAnimation { target: root; property: "opacity"; to: 0.4; duration: 35 }
                NumberAnimation { target: root; property: "opacity"; to: 1;   duration: 45 }
            }
            SequentialAnimation {
                id: closeAnim
                NumberAnimation { target: root; property: "opacity"; to: 0.4; duration: 30 }
                NumberAnimation { target: root; property: "opacity"; to: 1;   duration: 25 }
                NumberAnimation { target: win;  property: "reveal";  to: 0;   duration: 120 }
                ScriptAction { script: { win.visible = false; win.closing = false } }
            }
            SequentialAnimation {                       // short glitch when switching pages
                id: flick
                NumberAnimation { target: pageLoader; property: "opacity"; to: 0.3; duration: 35 }
                NumberAnimation { target: pageLoader; property: "opacity"; to: 1;   duration: 45 }
            }

            CutFrame { anchors.fill: parent; cut: 28; lw: 1.5; fill: Theme.bg; stroke: Theme.coral }

            // key handling lives here; pages hand focus back through focusBack()
            Item {
                id: keys
                focus: true
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Escape) {
                        win.close(); event.accepted = true
                    } else if (event.key >= Qt.Key_1 && event.key < Qt.Key_1 + win.pages.length) {
                        win.page = event.key - Qt.Key_1; event.accepted = true
                    } else if (event.key === Qt.Key_Down || event.key === Qt.Key_Tab) {
                        win.page = (win.page + 1) % win.pages.length; event.accepted = true
                    } else if (event.key === Qt.Key_Up || event.key === Qt.Key_Backtab) {
                        win.page = (win.page + win.pages.length - 1) % win.pages.length; event.accepted = true
                    }
                }
            }

            Item {
                id: layout
                anchors { fill: parent; margins: 28 }

                // header
                Item {
                    id: head
                    anchors { left: parent.left; right: parent.right; top: parent.top }
                    height: 22
                    DecryptText {
                        id: title
                        anchors.left: parent.left
                        target: "SYSTEM CONFIG // " + win.pages[win.page].sub
                        stepMs: 18; perStep: 2
                        color: Theme.cyan
                        font.family: Theme.fontName; font.pixelSize: 16; font.bold: true; font.letterSpacing: 1
                    }
                    DecryptText {
                        id: hdr
                        anchors.right: parent.right
                        target: "05 KILO MICROCYBER BATTLEDECK V02 // ADMIN ACCESS"
                        stepMs: 18; perStep: 3
                        color: Theme.cyan
                        font.family: Theme.fontName; font.pixelSize: 11; font.bold: true; font.letterSpacing: 1
                    }
                }
                Rectangle {
                    id: rule
                    anchors { left: parent.left; right: parent.right; top: head.bottom; topMargin: 6 }
                    height: 1; color: Theme.dim
                }

                // footer
                Item {
                    id: foot
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                    height: 16
                    Text {
                        anchors.left: parent.left
                        text: "ROOT@ARCH-LAPTOP : ~ #"
                        color: Theme.cyan
                        font.family: Theme.fontName; font.pixelSize: 11; font.bold: true
                    }
                    Text {
                        anchors.right: parent.right
                        text: "[1-" + win.pages.length + "] PAGE    [ESC] CLOSE"
                        color: Theme.coral
                        font.family: Theme.fontName; font.pixelSize: 11; font.bold: true; font.letterSpacing: 1
                    }
                }

                // strip | sidebar | page
                Row {
                    anchors {
                        left: parent.left; right: parent.right
                        top: rule.bottom; topMargin: 16
                        bottom: foot.top; bottomMargin: 14
                    }
                    spacing: 10

                    Rectangle {
                        width: 22; height: parent.height; color: Theme.coral
                        Text {
                            anchors.centerIn: parent; rotation: -90
                            text: "CONFIG PROTOCOL // 104.008"
                            color: Theme.ink
                            font.family: Theme.fontName; font.pixelSize: 11; font.bold: true; font.letterSpacing: 2
                        }
                    }

                    Column {
                        id: side
                        width: 190
                        spacing: 8
                        Repeater {
                            model: win.pages
                            NavItem {
                                required property var modelData
                                required property int index
                                width: side.width
                                code: modelData.code
                                label: modelData.name
                                current: win.page === index
                                onClicked: { win.page = index; keys.forceActiveFocus() }
                            }
                        }
                    }

                    Item {
                        id: pageArea
                        width: parent.width - 22 - 190 - 20
                        height: parent.height
                        Loader {
                            id: pageLoader
                            anchors.fill: parent
                            active: win.visible
                            source: win.pages[win.page].file
                        }
                    }
                }
            }
        }
    }

    Connections {
        target: pageLoader.item
        ignoreUnknownSignals: true
        function onFocusBack() { keys.forceActiveFocus() }
    }
}
