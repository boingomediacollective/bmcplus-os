import QtQuick
import BMC.System
// What is behind the lock screen: its own picture, the desktop's background, or black.
Item {
    Rectangle { anchors.fill: parent; color: "black" }
    Image { visible: Pref.lockWall === "own"; anchors.fill: parent; source: visible ? Theme.pic("art/welcome.jpg") : ""; sourceSize.width: 1920; fillMode: Image.PreserveAspectCrop }
    Loader { anchors.fill: parent; active: Pref.lockWall === "desktop"; sourceComponent: Wall { drifts: false; Rectangle { anchors.fill: parent; color: "#0a1222"; opacity: .45 } } }   // darker, so the words stay readable
}
