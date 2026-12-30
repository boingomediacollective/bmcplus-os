import QtQuick
import BMC.System
import "hub.js" as Words
// Announcements everyone can read on the site.
HubPageBody {
    id: p
    property var app
    function flip(n) {
        const out = n.published
        app.confirm(out ? "Take “" + n.title + "” off the site?" : "Publish “" + n.title + "”?", out ? "It stays here as a draft." : n.banner ? "Everyone can read it, and visitors see it across the top of the site." : "Everyone can read it on the site’s news page.", out ? "Take it off" : "Publish",
            () => HubData.quick("announcements", n.id, out ? { published: false } : { published: true, published_at: new Date().toISOString() }, out ? "It’s off the site." : "It’s on the site."))
    }
    HubHead { title: "News"; Btn { height: 38; label: "Open the news page"; icon: "globe"; onClicked: p.app.browse(Hub.site + "/changelog") } Btn { height: 38; label: "Write news"; main: true; onClicked: p.app.edit("news") } }
    T { visible: !HubData.news.length; quiet: true; text: "Nothing written yet. Tell viewers what’s new, or that a show is coming." }
    Repeater {
        model: HubData.news
        Rectangle {
            id: n
            required property var modelData
            width: parent.width; height: body.implicitHeight + 36; radius: 12; color: Theme.fill
            Column {
                id: body
                x: 20; y: 18; width: parent.width - 40; spacing: 8
                Item { width: parent.width; height: 20
                    HubDot { size: 13; tone: n.modelData.published ? "good" : "off"; text: (n.modelData.published ? "Published" : "Draft") + (n.modelData.banner ? ", across the top of the site" : ""); width: parent.width - 120 }
                    T { quiet: true; font.pixelSize: 13; text: Words.dateText(n.modelData.published_at ?? n.modelData.created_at, HubData.now); anchors.right: parent.right } }
                T { text: n.modelData.title; font.pixelSize: 17; font.weight: Font.DemiBold; width: parent.width; wrapMode: Text.WordWrap }
                T { visible: text; text: n.modelData.body; width: Math.min(parent.width, 680); wrapMode: Text.WordWrap; maximumLineCount: 6; elide: Text.ElideRight }
                Row { spacing: 8; topPadding: 4
                    Btn { label: n.modelData.published ? "Take off the site" : "Publish"; onClicked: p.flip(n.modelData) }
                    Btn { label: "Edit"; onClicked: p.app.edit("news", n.modelData) }
                    Btn { label: "Delete"; icon: "trash"; onClicked: HubData.remove("announcements", n.modelData, "“" + n.modelData.title + "”") } }
            }
        }
    }
}
