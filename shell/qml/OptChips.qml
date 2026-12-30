import QtQuick
import BMC.System
Line {
    id: r
    property string key
    property var options: []
    property string value: key ? Pref[key] : ""
    signal picked(string id)
    Chips { options: r.options; value: r.value; onPicked: id => { if (r.key) Pref[r.key] = id; r.picked(id) } }
}
