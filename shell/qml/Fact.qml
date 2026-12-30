import QtQuick
// A row that only tells something.
Line {
    id: f
    property string value
    property color tone: Theme.quiet
    Accessible.role: Accessible.StaticText
    Accessible.name: title + ": " + value
    T { text: f.value; color: f.tone; width: Math.min(implicitWidth, f.width * .62); elide: Text.ElideRight }
}
