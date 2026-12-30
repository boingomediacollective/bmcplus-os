import QtQuick
import BMC.System
// New versions of bmcOS on an installed laptop. /usr/lib/bmcplus/disk does the work; this shows it.
Column {
    id: p
    property var info: ({ ready: true })
    property string problem
    readonly property var job: info.job ?? {}
    readonly property var fresh: info.new ?? null
    readonly property bool working: !!job.running
    readonly property bool staged: !!info.staged
    readonly property string trouble: problem || info.trouble || job.problem || ""
    Component.onCompleted: { Shell.readingNews = true; Laptop.ask("news") }
    Component.onDestruction: Shell.readingNews = false
    function go(name) { problem = ""; Laptop.ask(name) }
    Connections {
        target: Laptop
        function onAnswered(name, r) {
            if (!name.startsWith("news")) return
            if (r.problem) p.problem = r.problem
            else p.info = r
        }
    }
    Timer { interval: 1500; repeat: true; running: p.working || !!p.info.checking || !!p.info.code; onTriggered: Laptop.ask("news") }

    Line {
        first: true; title: "bmcOS " + (p.info.version ?? "")
        info: !p.info.ready ? "Updates aren’t set up in this version yet." : !p.info.account ? "Sign in to GitHub to get new versions."
            : p.info.checking ? "Looking for a new version" : p.staged ? "bmcOS " + p.info.staged + " takes over when you restart." : p.fresh ? "bmcOS " + p.fresh.version + " is out."
            : p.info.checked ? "Up to date. Checked " + Qt.formatDateTime(new Date(p.info.checked * 1000), "MMMM d, h:mm AP") + "." : "Not checked yet."
        Btn { visible: !!p.info.account && !p.working; enabled: !p.info.checking; label: "Check now"; onClicked: p.go("news_check") }
    }
    T { visible: text !== ""; text: p.trouble; color: Theme.error; font.weight: Font.Medium; width: parent.width; wrapMode: Text.WordWrap; bottomPadding: 12; Accessible.role: Accessible.AlertMessage }

    Rectangle {
        visible: !!p.fresh && !p.staged || p.staged; width: parent.width; height: card.height + 40; radius: 12; color: Theme.fill; border.color: Theme.fill2
        Column {
            id: card
            x: 20; y: 20; width: parent.width - 40; spacing: 12
            T { text: p.staged ? "bmcOS " + p.info.staged + " is ready" : "What’s new in bmcOS " + (p.fresh?.version ?? ""); font.pixelSize: 17; font.weight: Font.DemiBold }
            T { visible: !!p.fresh?.failed && !p.staged; width: parent.width; wrapMode: Text.WordWrap; color: Theme.error; text: "This version didn’t start on this laptop last time, so bmcOS went back by itself. You can wait for the next one." }
            T { visible: !!text; width: parent.width; wrapMode: Text.WordWrap; quiet: true; lineHeight: 1.3; textFormat: Text.PlainText; text: p.fresh?.notes ?? "" }
            Column {
                visible: p.working; width: parent.width; spacing: 8
                Rectangle { width: parent.width; height: 6; radius: 3; color: Theme.fill2; Rectangle { height: 6; radius: 3; color: Theme.main; width: Math.max(6, parent.width * (p.job.percent ?? 0) / 100); Behavior on width { NumberAnimation { duration: Theme.slow } } } }
                T { text: (p.job.step ?? "") + ", " + Math.round(p.job.percent ?? 0) + "%"; font.pixelSize: 13 }
                T { text: "Keep working. Nothing changes until you restart."; quiet: true; font.pixelSize: 13 }
            }
            Row {
                spacing: 12; visible: !p.working
                Btn { visible: !p.staged; main: true; label: p.fresh?.failed ? "Try it again" : "Download"; onClicked: p.go("news_get") }
                Btn { visible: p.staged; main: true; label: "Restart now"; onClicked: Sys.restart() }
                T { anchors.verticalCenter: parent.verticalCenter; quiet: true; font.pixelSize: 13; text: p.staged ? "Or just carry on. It’s used the next time you restart." : ((p.fresh?.size ?? 0) / 1e9).toFixed(1) + " GB" }
            }
        }
    }
    Item { width: 1; height: 14 }

    Line {
        visible: !!p.info.ready; title: "GitHub"
        info: p.info.account ? "Signed in as " + p.info.account + ". It can only read bmcOS." : "New versions are kept in your private GitHub repository. You sign in once."
        Btn { label: p.info.account ? "Sign out" : p.info.code ? "New code" : "Sign in"; onClicked: p.go(p.info.account ? "news_sign_out" : "news_sign_in") }
    }
    Column {
        visible: !!p.info.code; width: parent.width; spacing: 10; bottomPadding: 18
        T { width: parent.width; wrapMode: Text.WordWrap; text: "On your phone, open github.com/login/device, sign in, and type:" }
        Rectangle {
            width: code.implicitWidth + 48; height: 64; radius: 10; color: Theme.fill; border.color: Theme.fill2
            T { id: code; anchors.centerIn: parent; text: p.info.code ?? ""; font.pixelSize: 30; font.weight: Font.DemiBold; font.letterSpacing: 4; font.features: ({ tnum: 1 }) }
        }
        T { quiet: true; font.pixelSize: 13; text: "Waiting for GitHub. The code works for 15 minutes." }
    }
    Line {
        visible: !!p.info.first; title: "This laptop goes first"
        info: "You get each version before the other laptop. When it works well, open it on GitHub and untick “Set as a pre-release”."
    }
}
