import QtQuick
import Quickshell
import Quickshell.Io

// Wi-Fi through iwd (iwctl). Scan, connect (asks for the passphrase on new secured networks), disconnect.
Item {
    id: page
    signal focusBack()

    property string dev: ""
    property bool connected: false
    property string current: ""
    property string ip: ""
    property var nets: []
    property var known: []
    property string askFor: ""
    property string pendingSsid: ""
    property string msg: ""

    function strip(s) { return s.replace(/\x1b\[[0-9;]*[A-Za-z]/g, "") }
    function say(s) { msg = s; msgT.restart() }

    function parseNets(raw) {
        var out = []
        var lines = raw.split("\n")
        for (var i = 0; i < lines.length; i++) {
            var ln = lines[i]
            var m = strip(ln).match(/^\s*(>)?\s*(.+?)\s{2,}(open|psk|8021x|wep)\s+(\*+)\s*$/)
            if (!m) continue
            // signal: count the stars that come before the first colour change (the dim ones are the unused bars)
            var tail = ln.substring(ln.lastIndexOf(m[3]) + m[3].length)
            var segs = tail.split(/\x1b\[[0-9;]*m/)
            var bars = m[4].length
            for (var k = 0; k < segs.length; k++) {
                var c = (segs[k].match(/\*/g) || []).length
                if (c > 0) { bars = c; break }
            }
            out.push({ ssid: m[2], sec: m[3], bars: Math.min(4, bars) })
        }
        return out
    }

    function parseKnown(raw) {
        var out = []
        var lines = strip(raw).split("\n")
        for (var i = 0; i < lines.length; i++) {
            var m = lines[i].match(/^\s*(.+?)\s{2,}(open|psk|8021x|wep)\s+/)
            if (m) out.push(m[1])
        }
        return out
    }

    function parseShow(raw) {
        var t = strip(raw)
        var st = t.match(/^\s*State\s+(\S+)/m)
        var cn = t.match(/^\s*Connected network\s+(.+?)\s*$/m)
        var ip4 = t.match(/^\s*IPv4 address\s+(\S+)/m)
        connected = st ? st[1] === "connected" : false
        current = cn ? cn[1] : ""
        ip = ip4 ? ip4[1] : ""
        if (pendingSsid !== "") {
            say((connected && current === pendingSsid) ? "LINK ESTABLISHED // " + pendingSsid : "ACCESS DENIED // " + pendingSsid + " // CHECK PASSPHRASE")
            pendingSsid = ""
        }
    }

    function refresh() { showP.running = true; knownP.running = true; getP.running = true }
    function rescan() {
        if (dev === "") return
        say("SCANNING ...")
        scanP.running = true
    }

    function connect(ssid, pass) {
        if (connP.running) return
        pendingSsid = ssid
        say("CONNECTING // " + ssid)
        var cmd = ["iwctl"]
        if (pass !== "") cmd.push("--passphrase", pass)
        cmd.push("station", dev, "connect", ssid)
        connP.command = cmd
        connP.running = true
    }

    function tryConnect(n) {
        if (n.sec === "open" || known.indexOf(n.ssid) >= 0) connect(n.ssid, "")
        else if (n.sec === "8021x") say("ENTERPRISE NETWORK // NEEDS AN iwd PROFILE, NOT SUPPORTED HERE")
        else { askFor = n.ssid; pwInput.text = ""; pwInput.forceActiveFocus() }
    }

    function disconnectNow() {
        Quickshell.execDetached(["iwctl", "station", dev, "disconnect"])
        say("DISCONNECTING ...")
        afterT.restart()
    }

    function cancelAsk() { askFor = ""; pwInput.text = ""; page.focusBack() }
    function submitAsk() {
        if (pwInput.text.length < 8) { say("PASSPHRASE TOO SHORT // 8+ CHARACTERS"); return }
        var s = askFor, p = pwInput.text
        askFor = ""; pwInput.text = ""
        page.focusBack()
        connect(s, p)
    }

    Timer { id: msgT; interval: 7000; onTriggered: page.msg = "" }
    Timer { id: getT; interval: 1500; onTriggered: getP.running = true }
    Timer { id: afterT; interval: 1200; onTriggered: page.refresh() }
    Timer { interval: 4000; repeat: true; running: page.dev !== ""; onTriggered: showP.running = true }

    Process {
        id: devP
        command: ["sh", "-c", "ls /sys/class/net | grep -m1 '^wl'"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                page.dev = text.trim()
                if (page.dev !== "") { page.refresh(); page.rescan() }
            }
        }
    }
    Process { id: scanP; command: ["iwctl", "station", page.dev, "scan"]; onExited: getT.restart() }
    Process {
        id: getP
        command: ["iwctl", "station", page.dev, "get-networks"]
        stdout: StdioCollector { onStreamFinished: page.nets = page.parseNets(text) }
    }
    Process {
        id: knownP
        command: ["iwctl", "known-networks", "list"]
        stdout: StdioCollector { onStreamFinished: page.known = page.parseKnown(text) }
    }
    Process {
        id: showP
        command: ["iwctl", "station", page.dev, "show"]
        stdout: StdioCollector { onStreamFinished: page.parseShow(text) }
    }
    Process { id: connP; onExited: { showP.running = true; getP.running = true } }

    // ---------- status card ----------
    Item {
        id: statusCard
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: 74
        CutFrame { anchors.fill: parent; cut: 14; lw: 1; stroke: page.connected ? Theme.cyan : Theme.dim; fill: Theme.panel }
        Rectangle { width: 4; height: parent.height; color: page.connected ? Theme.warn : Theme.dim }
        Column {
            x: 18
            anchors.verticalCenter: parent.verticalCenter
            spacing: 3
            Text {
                text: page.dev === "" ? "NO WIRELESS INTERFACE" : (page.connected ? "LINKED // " + page.current : "OFFLINE")
                color: page.dev === "" ? Theme.red : Theme.cyan
                font.family: Theme.fontName; font.pixelSize: 19; font.bold: true; font.letterSpacing: 1
            }
            Text {
                text: page.msg !== "" ? page.msg : ((page.dev !== "" ? "IF " + page.dev.toUpperCase() : "") + (page.ip !== "" ? "     IPV4 " + page.ip : ""))
                color: page.msg !== "" ? Theme.warn : Theme.dim
                font.family: Theme.fontName; font.pixelSize: 12; font.bold: true; font.letterSpacing: 1
            }
        }
        Row {
            anchors { right: parent.right; rightMargin: 24; verticalCenter: parent.verticalCenter }
            spacing: 10
            HudButton { visible: page.connected; label: "DISCONNECT"; onClicked: page.disconnectNow() }
            HudButton { label: "RESCAN"; primary: true; enabled: page.dev !== ""; onClicked: page.rescan() }
        }
    }

    // ---------- passphrase prompt ----------
    Item {
        id: pwPanel
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        visible: page.askFor !== ""
        height: visible ? 74 : 0
        CutFrame { anchors.fill: parent; cut: 14; lw: 1.5; stroke: Theme.warn; fill: Theme.maroon }
        Text {
            x: 18; y: 8
            text: "PASSPHRASE // " + page.askFor
            color: Theme.warn
            font.family: Theme.fontName; font.pixelSize: 12; font.bold: true; font.letterSpacing: 2
        }
        Rectangle {
            x: 18; y: 30
            width: parent.width - 18 - 24 - 250; height: 32
            color: Theme.panel; border.color: Theme.dim; border.width: 1
            TextInput {
                id: pwInput
                anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                verticalAlignment: TextInput.AlignVCenter
                echoMode: TextInput.Password
                passwordCharacter: "█"
                color: Theme.cyan
                selectionColor: Theme.coral; selectedTextColor: Theme.ink
                font.family: Theme.fontName; font.pixelSize: 16; font.bold: true
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Escape) { page.cancelAsk(); event.accepted = true }
                    else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) { page.submitAsk(); event.accepted = true }
                }
            }
        }
        Row {
            anchors { right: parent.right; rightMargin: 24; bottom: parent.bottom; bottomMargin: 12 }
            spacing: 10
            HudButton { label: "CONNECT"; primary: true; onClicked: page.submitAsk() }
            HudButton { label: "CANCEL"; onClicked: page.cancelAsk() }
        }
    }

    // ---------- network list ----------
    ListView {
        id: list
        anchors {
            left: parent.left; right: parent.right
            top: statusCard.bottom; topMargin: 12
            bottom: pwPanel.top; bottomMargin: pwPanel.visible ? 12 : 0
        }
        clip: true
        spacing: 6
        boundsBehavior: Flickable.StopAtBounds
        model: page.nets

        delegate: Item {
            id: row
            required property var modelData
            required property int index
            readonly property bool active: page.connected && modelData.ssid === page.current
            readonly property bool saved: page.known.indexOf(modelData.ssid) >= 0
            width: list.width - 10
            height: 52

            CutFrame {
                anchors.fill: parent
                cut: 14; lw: 1
                stroke: row.active ? Theme.cyan : Theme.dim
                fill: row.active ? Theme.maroon : Theme.panel
            }
            Rectangle { width: 4; height: parent.height; color: row.active ? Theme.warn : "transparent" }

            Column {
                x: 18
                anchors.verticalCenter: parent.verticalCenter
                spacing: 1
                Text {
                    text: row.modelData.ssid
                    color: Theme.cyan
                    font.family: Theme.fontName; font.pixelSize: 17; font.bold: true; font.letterSpacing: 1
                }
                Text {
                    text: row.modelData.sec.toUpperCase() + (row.saved ? "   //   SAVED" : "")
                    color: Theme.dim
                    font.family: Theme.fontName; font.pixelSize: 11; font.bold: true; font.letterSpacing: 1
                }
            }

            Row {                                   // signal bars
                anchors { right: btn.left; rightMargin: 26; verticalCenter: parent.verticalCenter }
                spacing: 3
                Repeater {
                    model: 4
                    Rectangle {
                        required property int index
                        width: 6; height: 5 + index * 4
                        anchors.bottom: parent.bottom
                        color: index < row.modelData.bars ? Theme.cyan : Theme.dim
                    }
                }
            }
            HudButton {
                id: btn
                anchors { right: parent.right; rightMargin: 20; verticalCenter: parent.verticalCenter }
                width: 112; height: 30
                primary: !row.active
                label: row.active ? "DISCONNECT" : "CONNECT"
                onClicked: row.active ? page.disconnectNow() : page.tryConnect(row.modelData)
            }
        }
    }
    Text {
        visible: page.dev !== "" && page.nets.length === 0
        anchors { horizontalCenter: list.horizontalCenter; top: statusCard.bottom; topMargin: 40 }
        text: "NO SIGNAL // PRESS RESCAN"
        color: Theme.red
        font.family: Theme.fontName; font.pixelSize: 14; font.bold: true; font.letterSpacing: 2
    }
}
