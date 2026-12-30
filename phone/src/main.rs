//! Phones and bmcOS. The desktop starts this, and they talk in lines of JSON: orders come in, news goes out.
//! It ends when the desktop does.

mod cam;
mod names;
mod net;
mod share;
mod video;

use serde_json::Value;
use std::io::Write;
use std::path::PathBuf;
use tokio::io::{AsyncBufReadExt, BufReader};

fn tell(v: Value) {
    let mut o = std::io::stdout().lock();
    if writeln!(o, "{v}").and_then(|_| o.flush()).is_err() { std::process::exit(0); }
}

fn main() {
    // Nothing this program keeps is for other programs to read.
    unsafe { libc::prctl(libc::PR_SET_DUMPABLE, 0, 0, 0, 0) };
    tokio::runtime::Builder::new_multi_thread().worker_threads(2).enable_all().build().unwrap().block_on(work());
}

async fn work() {
    let port = |k: &str, n: u16| std::env::var(k).ok().and_then(|p| p.parse().ok()).unwrap_or(n);
    let dir = std::env::args().nth(1).map(PathBuf::from).expect("bmc-phone FOLDER");
    let id = match net::Identity::load(&dir, "files", &["bmcOS".into()], 3650) { Ok(i) => i, Err(e) => { eprintln!("identity: {e}"); std::process::exit(1) } };
    let share = share::Share::new(id, port("BMC_PHONE_PORT", 53317), port("BMC_PHONE_GROUP", 53317), tell);
    let cam = cam::Cam::new(dir, port("BMC_PHONE_CAMERA_PORT", 53318), tell);
    tokio::spawn(share.clone().run());
    tokio::spawn(cam.clone().run());
    let mut lines = BufReader::new(tokio::io::stdin()).lines();
    while let Ok(Some(l)) = lines.next_line().await {
        let Ok(v) = serde_json::from_str::<Value>(&l) else { continue };
        let word = |k: &str| v[k].as_str().unwrap_or("").to_string();
        let yes = v["on"] == true;
        match v["do"].as_str().unwrap_or("") {
            "me" => {
                let mut m = share.me.lock().unwrap();
                m.name = Some(names::shown(&word("name"), 40)).filter(|n| !n.is_empty()).unwrap_or("bmcOS".into());
                m.folder = word("folder").into();
                m.on = yes;
                m.locked = v["locked"] == true;
            }
            "look" => share.look(yes),
            "knock" => { tokio::spawn(share.clone().knock()); }
            "answer" => share.decide(&word("id"), v["yes"] == true),
            "send" => {
                let paths = v["paths"].as_array().into_iter().flatten().filter_map(|p| p.as_str().map(PathBuf::from)).collect();
                tokio::spawn(share.clone().send(word("to"), paths, word("text"), word("id")));
            }
            "stop" => share.stop(&word("id")),
            "camera" => { let cam = cam.clone(); let _ = tokio::task::spawn_blocking(move || cam.turn(yes)).await; }
            _ => {}
        }
    }
    cam.turn(false);
    std::thread::sleep(std::time::Duration::from_millis(400));   // time to put the camera away
    std::process::exit(0);
}
