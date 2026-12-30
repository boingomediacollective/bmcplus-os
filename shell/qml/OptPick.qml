import QtQuick
import BMC.System
Line {
    id: r
    property string key
    property var options: []
    property var value: key ? Pref[key] : undefined
    property string hint: "Choose"
    signal picked(var id)
    Pick { label: r.title; hint: r.hint; options: r.options; value: r.value; onPicked: id => { if (r.key) Pref[r.key] = id; r.picked(id) } }
}
