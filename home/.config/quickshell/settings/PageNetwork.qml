import QtQuick
import Quickshell
import Quickshell.Io

// Wi-Fi through NetworkManager (nmcli). Scan, connect (asks for the passphrase on new secured networks), disconnect.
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
    property bool newProfile: false
    property string msg: ""

    function say(s) { msg = s; msgT.restart() }

    // nmcli -t separates fields with ":" and escapes real ones as "\:"
    function fields(line) {
        var out = [""]
        for (var i = 0; i < line.length; i++) {
            if (line[i] === "\\" && i + 1 < line.length) out[out.length - 1] += line[++i]
            else if (line[i] === ":") out.push("")
            else out[out.length - 1] += line[i]
        }
        return out
    }

    function parseNets(raw) {
        var best = {}
        var lines = raw.split("\n")
        for (var i = 0; i < lines.length; i++) {
            var f = fields(lines[i])               // SIGNAL, SECURITY, SSID
            if (f.length < 3 || f[2] === "") continue
            var sig = parseInt(f[0]) || 0
            var sec = f[1].indexOf("802.1X") >= 0 ? "8021x" : (f[1] === "" || f[1] === "--" ? "open" : "psk")
            if (!best[f[2]] || sig > best[f[2]].sig)
                best[f[2]] = { ssid: f[2], sec: sec, sig: sig, bars: Math.max(1, Math.min(4, Math.ceil(sig / 25))) }
        }
        return Object.keys(best).map(k => best[k]).sort((a, b) => b.sig - a.sig)
    }

    function parseKnown(raw) {
        var out = []
        var lines = raw.split("\n")
        for (var i = 0; i < lines.length; i++) {
            var f = fields(lines[i])               // NAME, TYPE
            if (f[1] === "802-11-wireless") out.push(f[0])
        }
        return out
    }

    function parseShow(raw) {
        var isUp = false, name = "", addr = ""
        var lines = raw.split("\n")
        for (var i = 0; i < lines.length; i++) {
            var f = fields(lines[i])
            if (f[0] === "GENERAL.STATE") isUp = f[1].indexOf("100 ") === 0
            else if (f[0].indexOf("IP4.ADDRESS") === 0 && addr === "") addr = f[1]
            else if (f[0] === "GENERAL.CONNECTION") name = f[1]
            else if (f[0] === "*") name = f[1]     // real SSID of the network in use
        }
        connected = isUp
        current = isUp ? name : ""
        ip = isUp ? addr : ""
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
        newProfile = known.indexOf(ssid) < 0
        say("CONNECTING // " + ssid)
        if (pass !== "") connP.command = ["nmcli", "device", "wifi", "connect", ssid, "password", pass, "ifname", dev]
        else if (!newProfile) connP.command = ["nmcli", "connection", "up", "id", ssid, "ifname", dev]
        else connP.command = ["nmcli", "device", "wifi", "connect", ssid, "ifname", dev]
        connP.running = true
    }

    function tryConnect(n) {
        if (n.sec === "open" || known.indexOf(n.ssid) >= 0) connect(n.ssid, "")
        else if (n.sec === "8021x") say("ENTERPRISE NETWORK // NEEDS AN iwd PROFILE, NOT SUPPORTED HERE")
        else { askFor = n.ssid; pwInput.text = ""; pwInput.forceActiveFocus() }
    }

    function disconnectNow() {
        Quickshell.execDetached(["nmcli", "device", "disconnect", dev])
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
    Process {
        id: scanP
        command: ["nmcli", "device", "wifi", "rescan", "ifname", page.dev]
        onExited: getT.restart()
    }
    Process {
        id: getP
        command: ["nmcli", "-t", "-f", "SIGNAL,SECURITY,SSID", "device", "wifi", "list", "ifname", page.dev, "--rescan", "no"]
        stdout: StdioCollector { onStreamFinished: page.nets = page.parseNets(text) }
    }
    Process {
        id: knownP
        command: ["nmcli", "-t", "-f", "NAME,TYPE", "connection", "show"]
        stdout: StdioCollector { onStreamFinished: page.known = page.parseKnown(text) }
    }
    Process {
        id: showP
        command: ["sh", "-c", "nmcli -t -f GENERAL.STATE,GENERAL.CONNECTION,IP4.ADDRESS device show \"$1\"; nmcli -t -f IN-USE,SSID device wifi list ifname \"$1\" --rescan no | grep '^[*]'", "sh", page.dev]
        environment: ({ LC_ALL: "C.UTF-8" })
        stdout: StdioCollector { onStreamFinished: page.parseShow(text) }
    }
    Process {
        id: connP
        onExited: exitCode => {
            var s = page.pendingSsid
            page.pendingSsid = ""
            if (exitCode === 0) page.say("LINK ESTABLISHED // " + s)
            else {
                page.say("ACCESS DENIED // " + s + " // CHECK PASSPHRASE")
                // drop the half-made profile so the next try asks for the passphrase again
                if (page.newProfile) Quickshell.execDetached(["nmcli", "connection", "delete", "id", s])
            }
            afterT.restart()
        }
    }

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
                text: page.dev === "" ? "NO WIRELESS INTERFACE" : (page.connected ? (page.ip !== "" ? "LINKED // " : "NO IP // ") + page.current : "OFFLINE")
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
