import QtQuick
import "hub.js" as Words
// A premiere for a video that is already there.
HubSheet {
    id: f
    property var app
    property var episode
    title: "Premiere " + episode.name; yes: "Set premiere"
    fits: when.at > Date.now()
    T { quiet: true; width: parent.width; wrapMode: Text.WordWrap; text: "Everyone watches it together, with a countdown and chat. After that it stays on the site to watch any time." + (f.episode.published ? "" : " It’s hidden now, and gets published for the premiere.") }
    HubWhen { id: when; label: "Starts"; info: at && at <= Date.now() ? "Pick a time that is still ahead." : ""; onPicked: f.dirty = true }
    onGo: { busy = true; HubData.premiere(episode.id, when.at, episode.duration_seconds, bad => { if (bad) { fail(bad); return } HubData.said("The premiere is set.", false, null); HubData.load(); closed() }) }
}
