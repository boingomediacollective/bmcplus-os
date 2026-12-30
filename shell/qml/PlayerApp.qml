import QtQuick
import QtQuick.Window
import QtMultimedia
import BMC.System
// Plays video and sound files.
FocusScope {
    id: v
    property string path
    property var others: []
    readonly property bool video: play.hasVideo
    readonly property bool going: play.playbackState === MediaPlayer.PlayingState
    readonly property string title: path ? path.split("/").pop() : ""
    property bool still: false
    focus: true
    function show(file) { path = file; relay.wipe(); others = Files.beside(file); play.source = Desk.fileUrl(file); play.play(); forceActiveFocus() }
    function step(n) { const i = others.indexOf(path) + n; if (i >= 0 && i < others.length) show(others[i]) }
    function toggle() { going ? play.pause() : play.play() }
    function time(ms) { const s = Math.floor(ms / 1000), m = Math.floor(s / 60), h = Math.floor(m / 60); return (h ? h + ":" + ("0" + m % 60).slice(-2) : m) + ":" + ("0" + s % 60).slice(-2) }
    function big() { const w = Window.window; w.visibility === Window.FullScreen ? w.showNormal() : w.showFullScreen() }
    readonly property bool wide: Window.window?.visibility === Window.FullScreen
    onGoingChanged: { Shell.watching = going && video; tell() }
    onVideoChanged: Shell.watching = going && video
    function tell() { Playing.ours(path && !play.error ? title.replace(/\.[^.]+$/, "") : "", going, others.length > 1) }
    onTitleChanged: tell()
    onOthersChanged: tell()
    Connections { target: Playing; function onAsked(what) { what === "Next" ? v.step(1) : what === "Previous" ? v.step(-1) : v.toggle() } }
    Component.onDestruction: { Shell.watching = false; Playing.ours("", false, false) }
    Keys.onSpacePressed: if (path) toggle()
    Keys.onLeftPressed: play.position = Math.max(0, play.position - 5000)
    Keys.onRightPressed: play.position = Math.min(play.duration, play.position + 5000)
    Keys.onEscapePressed: if (wide) big()
    Keys.onPressed: e => { if (e.key === Qt.Key_F && path) big() }
    Rectangle { anchors.fill: parent; color: v.video ? "black" : Theme.solid }
    Relay { id: relay; to: out.videoSink }
    MediaPlayer { id: play; videoOutput: relay.sink; audioOutput: AudioOutput { id: ao } onMediaStatusChanged: if (mediaStatus === MediaPlayer.EndOfMedia && !hasVideo) v.step(1) }
    VideoOutput { id: out; anchors { fill: parent; bottomMargin: v.wide ? 0 : 56 } visible: v.video }
    HoverHandler { id: hv; onPointChanged: { v.still = false; rest.restart() } cursorShape: v.still && v.wide ? Qt.BlankCursor : Qt.ArrowCursor }
    Timer { id: rest; interval: 2200; onTriggered: v.still = true }
    TapHandler { onTapped: if (v.path) v.toggle(); onDoubleTapped: if (v.video) v.big() }
    Column {
        visible: !v.video; anchors.centerIn: parent; anchors.verticalCenterOffset: -28; spacing: 14; width: parent.width - 60
        AppIcon { app: "player"; size: 96; anchors.horizontalCenter: parent.horizontalCenter }
        T { text: v.title || "Player"; font.pixelSize: 20; font.weight: Font.DemiBold; width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideMiddle }
        T { visible: text !== ""; text: play.error ? "This file couldn’t be played." : v.path ? "" : "Open a video or a song from Files."; quiet: true; anchors.horizontalCenter: parent.horizontalCenter }
        Btn { visible: !v.path; label: "Open Files"; main: true; anchors.horizontalCenter: parent.horizontalCenter; onClicked: Shell.open("files") }
    }
    Rectangle {
        visible: v.path !== "" && (!v.wide || !v.still || !v.going); width: parent.width; height: 56; anchors.bottom: parent.bottom; color: v.wide ? Qt.alpha(Theme.solid, .9) : Theme.solid
        TapHandler {}
        Row {
            id: left; x: 12; spacing: 6; anchors.verticalCenter: parent.verticalCenter
            Btn { visible: v.others.length > 1; label: ""; icon: "back"; Accessible.name: "Previous"; onClicked: v.step(-1) }
            Btn { label: ""; main: true; icon: v.going ? "pause" : "play"; Accessible.name: v.going ? "Pause" : "Play"; onClicked: v.toggle() }
            Btn { visible: v.others.length > 1; label: ""; icon: "next"; Accessible.name: "Next"; onClicked: v.step(1) }
            T { text: v.time(play.position); anchors.verticalCenter: parent.verticalCenter; leftPadding: 8 }
        }
        Slide { label: "Position"; step: .02; anchors { left: left.right; leftMargin: 12; right: right.left; rightMargin: 12; verticalCenter: parent.verticalCenter } value: play.duration ? play.position / play.duration : 0; onMoved: p => play.position = p * play.duration }
        Row {
            id: right; anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter } spacing: 10
            T { text: v.time(play.duration); anchors.verticalCenter: parent.verticalCenter }
            Slide { visible: v.width > 640; label: "Volume"; width: 90; value: ao.volume; onMoved: p => ao.volume = p; anchors.verticalCenter: parent.verticalCenter }
            Btn { visible: v.video; label: ""; icon: "full"; Accessible.name: "Fill the screen"; onClicked: v.big() }
        }
    }
}
