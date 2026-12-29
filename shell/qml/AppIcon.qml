import QtQuick
import QtQuick.Window
// Our own apps: platinum on a black tile. Everyone else's: their own icon.
Item {
    id: a
    property string app
    property int size: 50
    property bool bare: false
    property string pic: Shell.app(app)?.icon ?? ""     // an added app's own icon
    readonly property bool ours: ["hub", "files", "toolbox", "settings", "shared", "trash", "text", "photos", "player", "calc", "terminal", "recorder"].includes(app)
    width: size; height: size
    Rectangle {
        visible: a.ours && !a.bare
        anchors.fill: parent; radius: a.size * .235
        border.width: 1; border.color: Qt.rgba(.89, .91, .96, .3)
        gradient: Gradient {
            GradientStop { position: 0; color: "#23262d" }
            GradientStop { position: .62; color: "#08090d" }
        }
    }
    Image {
        anchors.centerIn: parent
        width: a.ours && !a.bare ? a.size * .86 : a.size; height: width
        sourceSize: Qt.size(Math.ceil(width * Screen.devicePixelRatio), Math.ceil(width * Screen.devicePixelRatio))
        source: a.pic ? a.pic : a.app ? Theme.pic("icons/" + a.app + ".png") : ""
        smooth: true
    }
}
