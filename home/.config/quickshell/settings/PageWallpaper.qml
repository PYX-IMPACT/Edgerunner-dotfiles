import QtQuick
import Quickshell
import Quickshell.Io
import Qt.labs.folderlistmodel

// Wallpaper: on/off switch + an in-panel image browser. Picking an image runs your wall script with it
// (wall copies it to ~/Pictures/Current.jpg and restarts swaybg).
Item {
    id: page
    signal focusBack()

    property bool wall: false
    property int rev: 0

    function setWall(v) {
        page.wall = v
        if (v) Quickshell.execDetached(Theme.wallStart)
        else Quickshell.execDetached(["pkill", "-x", Theme.wallProc])
        verifyT.restart()
    }
    function pick(path) {
        Quickshell.execDetached(Theme.wallStart.concat([path]))
        page.wall = true
        verifyT.restart()
    }
    function pathOf(u) { return decodeURIComponent(String(u).replace("file://", "")) }

    Component.onCompleted: wallP.running = true
    Timer { id: verifyT; interval: 900; onTriggered: { wallP.running = true; page.rev++ } }
    Process {
        id: wallP
        command: ["pgrep", "-x", Theme.wallProc]
        onExited: (code, status) => page.wall = (code === 0)
    }

    FolderListModel {
        id: fm
        folder: "file://" + Theme.wallDir
        nameFilters: ["*.jpg", "*.jpeg", "*.png", "*.webp", "*.bmp"]
        caseSensitive: false
        showDirs: true
        showDirsFirst: true
        showDotAndDotDot: false
        showHidden: false
    }

    // ---------- current wallpaper + switch ----------
    Item {
        id: top
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: 96

        Rectangle {
            id: previewBox
            x: 0; y: 0; width: 160; height: 90
            color: Theme.panel; border.color: Theme.cyan; border.width: 1
            Image {
                anchors { fill: parent; margins: 2 }
                source: "file://" + Theme.wallCurrent + "?r=" + page.rev
                cache: false
                asynchronous: true
                fillMode: Image.PreserveAspectCrop
                sourceSize.width: 320; sourceSize.height: 180
            }
            Text {
                anchors { left: parent.left; bottom: parent.bottom; margins: 4 }
                text: "ACTIVE"
                color: Theme.warn
                font.family: Theme.fontName; font.pixelSize: 10; font.bold: true; font.letterSpacing: 2
            }
        }
        HudToggle {
            anchors { left: previewBox.right; leftMargin: 14; right: parent.right; verticalCenter: previewBox.verticalCenter }
            label: "WALLPAPER"
            sub: "PROCESS: " + Theme.wallProc.toUpperCase() + "   //   OFF = BARE BACKGROUND"
            checked: page.wall
            onToggled: v => page.setWall(v)
        }
    }

    // ---------- browser bar ----------
    Item {
        id: bar
        anchors { left: parent.left; right: parent.right; top: top.bottom; topMargin: 12 }
        height: 32
        Row {
            id: barBtns
            spacing: 8
            HudButton { label: "▲ UP"; enabled: String(fm.parentFolder) !== ""; onClicked: fm.folder = fm.parentFolder }
            HudButton { label: "PICTURES"; onClicked: fm.folder = "file://" + Theme.wallDir }
            HudButton { label: "HOME"; onClicked: fm.folder = "file://" + Theme.home }
        }
        Text {
            anchors { left: barBtns.right; leftMargin: 14; right: parent.right; verticalCenter: parent.verticalCenter }
            elide: Text.ElideLeft
            text: page.pathOf(fm.folder)
            color: Theme.dim
            font.family: Theme.fontName; font.pixelSize: 13; font.bold: true; font.letterSpacing: 1
        }
    }

    // ---------- image grid ----------
    GridView {
        id: grid
        anchors { left: parent.left; right: parent.right; top: bar.bottom; topMargin: 10; bottom: parent.bottom }
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        cellWidth: Math.floor((width - 8) / 4)
        cellHeight: 108
        model: fm

        delegate: Item {
            id: cell
            required property string fileName
            required property string filePath
            required property bool fileIsDir
            required property url fileUrl
            width: grid.cellWidth
            height: grid.cellHeight
            property bool hit: false
            Timer { id: hitT; interval: 55; onTriggered: cell.hit = false }

            Item {
                anchors { fill: parent; margins: 4 }

                Rectangle { anchors.fill: parent; color: Theme.panel }
                Image {
                    visible: !cell.fileIsDir
                    anchors { fill: parent; margins: 2 }
                    source: cell.fileIsDir ? "" : cell.fileUrl
                    asynchronous: true
                    fillMode: Image.PreserveAspectCrop
                    sourceSize.width: 320; sourceSize.height: 180
                }
                Text {
                    visible: cell.fileIsDir
                    anchors.centerIn: parent
                    text: "▣"
                    color: Theme.coral
                    font.pixelSize: 38
                }
                Rectangle {
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 2 }
                    height: 20
                    color: "#d012080a"
                    Text {
                        anchors { fill: parent; leftMargin: 6; rightMargin: 6 }
                        verticalAlignment: Text.AlignVCenter
                        elide: Text.ElideMiddle
                        text: cell.fileName.toUpperCase()
                        color: cell.fileIsDir ? Theme.warn : Theme.cyan
                        font.family: Theme.fontName; font.pixelSize: 11; font.bold: true; font.letterSpacing: 1
                    }
                }
                CutFrame {
                    anchors.fill: parent
                    cut: 12; lw: 1.5
                    stroke: cell.hit ? "#ffffff" : (area.containsMouse ? Theme.cyan : Theme.dim)
                    fill: cell.hit ? "#66ff8a84" : "transparent"
                }
                MouseArea {
                    id: area
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: {
                        cell.hit = true; hitT.restart()
                        if (cell.fileIsDir) fm.folder = cell.fileUrl
                        else page.pick(cell.filePath)
                    }
                }
            }
        }
    }
    Text {
        visible: grid.count === 0
        anchors { horizontalCenter: grid.horizontalCenter; top: bar.bottom; topMargin: 60 }
        text: "NO IMAGES IN THIS FOLDER"
        color: Theme.red
        font.family: Theme.fontName; font.pixelSize: 14; font.bold: true; font.letterSpacing: 2
    }
}
