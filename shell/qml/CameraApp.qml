import QtQuick
import QtMultimedia
import BMC.System
// Camera: pictures and video from the laptop's camera, a USB camera or a phone that shows up as one.
FocusScope {
    id: a
    property bool video: false
    property int wait: Desk.load("camWait", 0)
    property bool mirror: Desk.load("camMirror", true)
    property string cam: Desk.load("camId", "")
    property bool mic: Desk.load("camMic", true)
    onWaitChanged: Desk.save("camWait", wait)
    onMirrorChanged: Desk.save("camMirror", mirror)
    onCamChanged: Desk.save("camId", cam)
    onMicChanged: Desk.save("camMic", mic)
    property int toGo: 0            // counting down
    property string last
    property string problem
    readonly property bool rolling: rec.recorderState !== MediaRecorder.StoppedState
    readonly property bool inUse: (Window.window?.visible ?? false) && Window.window.visibility !== Window.Minimized
    readonly property string title: "Camera"
    signal done()
    focus: true
    MediaDevices { id: all }
    readonly property var picked: all.videoInputs.find(c => "" + c.id === cam) ?? all.defaultVideoInput
    CaptureSession {
        id: ses
        camera: Camera { id: eye; active: (a.inUse || a.rolling) && all.videoInputs.length > 0; cameraDevice: a.picked; onErrorOccurred: (e, s) => a.problem = "The camera couldn’t be used. Another app may have it." ; onActiveChanged: if (active) a.problem = "" }
        videoOutput: out
        audioInput: a.video && a.mic && mics.audioInputs.length ? ear : null
        imageCapture: ImageCapture { id: shot; quality: ImageCapture.VeryHighQuality; onImageSaved: (id, path) => { a.last = path; Audio.play("screenshot") } onErrorOccurred: (id, e, s) => a.problem = "The picture couldn’t be saved. Is there room left?" }
        recorder: MediaRecorder { id: rec; quality: MediaRecorder.HighQuality; mediaFormat { fileFormat: MediaFormat.MPEG4; videoCodec: MediaFormat.VideoCodec.H264; audioCodec: MediaFormat.AudioCodec.AAC }
            onErrorOccurred: (e, s) => a.problem = "The video couldn’t be saved. Is there room left?"
            onRecorderStateChanged: if (recorderState === MediaRecorder.StoppedState && actualLocation != "") a.last = Files.locals([actualLocation])[0] ?? "" }
    }
    MediaDevices { id: mics }
    AudioInput { id: ear }
    Binding { target: Shell; property: "watching"; value: true; when: a.rolling }
    function name(folder, tail) { return Files.freshPath(folder, Qt.formatDateTime(new Date(), "yyyy-MM-dd HH.mm.ss") + tail) }
    function snap() {
        if (video) { rec.outputLocation = Desk.fileUrl(name(Desk.home + "/Videos/Camera", ".mp4")); rec.record() }
        else { shot.captureToFile(name(Desk.home + "/Pictures/Camera", ".jpg")); flash.restart() }
    }
    function press() {
        if (rolling) { rec.stop(); return }
        if (toGo > 0) { toGo = 0; count.stop(); return }
        if (!eye.active) return
        problem = ""
        if (wait) { toGo = wait; count.restart() } else snap()
    }
    function time(ms) { const s = Math.floor(ms / 1000), m = Math.floor(s / 60); return m + ":" + ("0" + s % 60).slice(-2) }
    function keepOpen() { if (!rolling) return false; rec.stop(); bye.start(); return true }
    Timer { id: bye; interval: 100; repeat: true; onTriggered: if (!a.rolling) { stop(); a.done() } }
    Timer { id: count; interval: 1000; repeat: true; onTriggered: { if (--a.toGo <= 0) { stop(); a.snap() } } }
    Keys.onSpacePressed: press()
    Keys.onReturnPressed: press()
    Pop { id: menu }

    Rectangle { anchors.fill: parent; color: "#050608" }
    VideoOutput { id: out; anchors { fill: parent; bottomMargin: 92 } mirrored: a.mirror; visible: eye.active; fillMode: VideoOutput.PreserveAspectFit }
    Rectangle { id: white; anchors.fill: out; color: "white"; opacity: 0; SequentialAnimation { id: flash; NumberAnimation { target: white; property: "opacity"; to: .8; duration: 40 } NumberAnimation { target: white; property: "opacity"; to: 0; duration: 260 } } }
    T { visible: a.toGo > 0; text: a.toGo; color: "white"; font.pixelSize: 140; font.weight: Font.DemiBold; style: Text.Outline; styleColor: "#80000000"; anchors.centerIn: out }
    Rectangle { visible: a.rolling; x: 16; y: 16; width: rt.implicitWidth + 40; height: 32; radius: 16; color: "#c0101420"; Rectangle { width: 10; height: 10; radius: 5; color: "#ff3448"; x: 13; anchors.verticalCenter: parent.verticalCenter } T { id: rt; x: 30; text: a.time(rec.duration); color: "white"; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter } }
    Column {
        visible: !eye.active; anchors.centerIn: out; spacing: 10; width: Math.min(400, parent.width - 60)
        Glyph { name: "camera"; size: 54; color: "#abb6c8"; anchors.horizontalCenter: parent.horizontalCenter }
        T { text: all.videoInputs.length ? "Starting the camera…" : "No camera was found. If your laptop has a camera switch or key, turn it on, or plug one in."; color: "#abb6c8"; width: parent.width; wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter }
    }
    T { visible: a.problem !== ""; text: a.problem; color: "#ffc2c8"; anchors { horizontalCenter: parent.horizontalCenter; bottom: bar.top; bottomMargin: 12 } }

    Rectangle {
        id: bar
        width: parent.width; height: 92; anchors.bottom: parent.bottom; color: Theme.solid
        Press {
            id: again
            visible: a.last !== ""; x: 18; width: 58; height: 58; radius: 9; label: "Open the last one"; anchors.verticalCenter: parent.verticalCenter
            onClicked: Shell.openFile(a.last, a.last.endsWith(".mp4") ? "video" : "picture")
            FileFace { size: 46; kind: a.last.endsWith(".mp4") ? "video" : "picture"; path: a.last; name: a.last.split("/").pop(); anchors.centerIn: parent }
        }
        Press {
            id: key
            width: 64; height: 64; radius: 32; anchors.centerIn: parent; enabled: eye.active; opacity: enabled ? 1 : .4; onClicked: a.press()
            label: a.rolling ? "Stop recording" : a.toGo ? "Stop the countdown" : a.video ? "Record a video" : "Take a picture"
            Rectangle { anchors.fill: parent; radius: 32; color: "transparent"; border.width: 4; border.color: Theme.ink }
            Rectangle { width: a.rolling || a.toGo ? 26 : 50; height: width; radius: a.rolling || a.toGo ? 6 : 25; color: a.video ? "#ff3448" : Theme.ink; opacity: key.down ? .7 : 1; anchors.centerIn: parent; Behavior on width { NumberAnimation { duration: Theme.quick } } }
        }
        Chips { visible: !a.rolling; anchors { right: key.left; rightMargin: 24; verticalCenter: parent.verticalCenter } options: [{ id: "p", name: "Photo" }, { id: "v", name: "Video" }]; value: a.video ? "v" : "p"; onPicked: id => a.video = id === "v" }
        Row {
            visible: !a.rolling; spacing: 4; anchors { left: key.right; leftMargin: 24; verticalCenter: parent.verticalCenter }
            Btn { icon: "timer"; label: a.wait ? a.wait + " s" : "Off"; Accessible.name: "Wait before it starts"; onClicked: a.wait = a.wait === 0 ? 3 : a.wait === 3 ? 10 : 0 }
            IconBtn { icon: "flip"; label: a.mirror ? "Mirrored while you look" : "Not mirrored"; on: a.mirror; onClicked: a.mirror = !a.mirror }
            IconBtn { visible: a.video; icon: a.mic ? "mic" : "mute"; label: a.mic ? "Sound on" : "Sound off"; onClicked: a.mic = !a.mic }
            IconBtn { visible: all.videoInputs.length > 1; icon: "camera"; label: "Choose a camera"; onClicked: menu.show(all.videoInputs.map(c => ({ name: c.description, on: "" + c.id === "" + a.picked.id, go: () => a.cam = "" + c.id }))) }
        }
    }
}
