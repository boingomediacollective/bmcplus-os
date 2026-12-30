import QtQuick
import BMC.System
// What BMC Hub knows is coming on bmcplus.tv, for the calendar. Only read, never changed here.
QtObject {
    function entry(c, title) { return { id: "bmc-" + c.kind + c.id, title: title, from: new Date(c.at), to: new Date(c.at + 36e5), whole: false, color: "red", day: new Date(c.at), bmc: true, notes: "", place: "bmcplus.tv", repeat: "", remind: -1 } }
    readonly property var list: HubData.coming.filter(c => c.at > 0).map(c => entry(c, (c.kind === "Live" ? "Live: " : "Premiere: ") + c.name))
        .concat((HubData.releases ?? []).filter(c => c.at > 0).map(c => entry(c, "Out: " + c.name)))
    Component.onCompleted: if (Session.signedIn && !HubData.ready) HubData.load()
}
