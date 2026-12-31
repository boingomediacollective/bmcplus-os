// Checks for talk.js, run by test_talk.cpp. Ends in "" when everything holds.
(function () {
    const wrong = []
    const same = (a, b, what) => { a = JSON.stringify(a); b = JSON.stringify(b); if (a !== b) wrong.push(what + ": got " + a + ", wanted " + b) }
    const at = (d, h, m) => new Date(2026, 11, d, h, m || 0).getTime()

    same([initials("Sam Lee"), initials("sam"), initials("  "), first("Sam Lee"), first("")], ["SL", "S", "", "Sam", "Your friend"], "names")
    same([span(0), span(65), span(3725)], ["0:00", "1:05", "1:02:05"], "how long a call is")
    same(newDay({ at: at(2, 0, 1) }, { at: at(1, 23, 59) }), true, "midnight")
    same(joined({ at: at(1, 9, 4), mine: true }, { at: at(1, 9), mine: true }), true, "soon after")
    same(joined({ at: at(1, 9, 4), mine: true }, { at: at(1, 9) , mine: false }), false, "someone else")
    same(joined({ at: at(1, 9), mine: true }, {}), false, "the first one")

    same(callLine({ call: "missed", mine: false }, "Sam Lee"), "Missed call from Sam", "missed")
    same(callLine({ call: "missed", mine: true }, "Sam Lee"), "Sam didn’t answer", "not answered")
    same(callLine({ call: "talked", video: true, secs: 20 }, "Sam"), "Video call, less than a minute", "short call")
    same(ended("lost", true, true, "Sam"), "The connection to Sam was lost.", "lost")
    same(ended("ended", true, true, "Sam"), "", "a normal end says nothing")
    same([brief({}), brief({ id: "1", gone: true }), brief({ id: "1", files: [{ name: "a.png" }, { name: "b" }] }), brief({ id: "1", text: "two\n lines" })], ["A message that isn’t here", "A deleted message", "2 files", "two lines"], "in one line")
    same([sent({ seq: 1 }, 2, 1), sent({ seq: 2 }, 2, 1), sent({ seq: 3 }, 2, 1)], ["Read", "Delivered", "Waiting for the other laptop"], "how far it got")

    same(rich("<b>&\"</b>\nhi", "#fff"), "&lt;b&gt;&amp;&quot;&lt;/b&gt;<br>hi", "markup is shown, not used")
    same(pieces("See https://bmcplus.tv/a?b=1. Ok"), [{ text: "See ", link: "" }, { text: "https://bmcplus.tv/a?b=1", link: "https://bmcplus.tv/a?b=1" }, { text: ". Ok", link: "" }], "links")
    same(rich("https://x.y/\"onclick=1", "red"), "<a href=\"https://x.y/\" style=\"color:red\">https://x.y/</a>&quot;onclick=1", "a link can't add to its tag")
    same(pieces("javascript:alert(1) file:///etc/passwd").filter(p => p.link).length, 0, "only web links")
    same([fileKind("A.PNG"), fileKind("x.mp4"), fileKind("none")], ["picture", "video", "other"], "kinds")
    return wrong.join("\n")
})()
