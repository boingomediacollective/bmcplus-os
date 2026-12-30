.pragma library
// What went wrong between the laptop and a phone, and what to do about it. `why` comes from phone/src/share.rs.
function why(m) {
    const who = m.who || "The phone"
    return ({
        no: who + " said no.",
        gone: "The phone isn’t there anymore. Open LocalSend on it and try again.",
        busy: who + " is busy with other files. Try again when it’s done.",
        quiet: "Nobody answered on the phone.",
        pin: who + " asks for a PIN. Turn off “Require PIN” in LocalSend’s settings on the phone, then try again.",
        files: "The files couldn’t be read. Were they moved?",
        other: "Another device answered at that address, so nothing was sent. Try again in a moment.",
    })[m.why] ?? "The connection was lost. Check that both are on the same Wi-Fi, then try again."
}
function state(m) {
    if (m.state === "asking") return "Waiting for a yes on the phone"
    if (m.state === "going") return m.name || (m.count === 1 ? "A file" : m.count + " files")
    if (m.state === "stopped") return "Stopped"
    if (m.state === "done") return (m.count === 1 ? "1 file" : m.count + " files") + (m.out ? " sent" : " saved")
    return m.out ? why(m) : (m.saved ? m.saved + " saved, " : "") + (m.failed || "Some") + " didn’t arrive"
}
function camera(problem) {
    return ({
        offline: "Connect to Wi-Fi first. The phone has to be on the same one.",
        busy: "Another program uses the camera’s connection. Restart the laptop and try again.",
        driver: "The camera couldn’t be added to this laptop. Restart it and try again.",
    })[problem] ?? (problem ? "The phone camera stopped. Turn it on again." : "")
}
