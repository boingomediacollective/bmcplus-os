import QtQuick
import QtQuick.Window
Image {
    property string name
    property color color: Theme.ink
    property int size: 18
    width: size; height: size
    sourceSize: Qt.size(Math.ceil(size * Screen.devicePixelRatio), Math.ceil(size * Screen.devicePixelRatio))
    source: name ? "image://glyph/" + name + "/" + Theme.hex(color) : ""
}
