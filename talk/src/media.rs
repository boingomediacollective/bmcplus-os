//! Sound and picture. Every kind has a pipeline of its own, so a camera that breaks never takes the sound
//! along. Packets travel as single datagrams: one byte for the kind, one for the call, then RTP.
use crate::{frames, net, patch};
use anyhow::{Context, Result, anyhow};
use bytes::{BufMut, Bytes, BytesMut};
use gst::prelude::*;
use gst_video::prelude::*;
use iroh::endpoint::Connection;
use std::{
    collections::VecDeque,
    os::fd::{AsRawFd, OwnedFd},
    path::PathBuf,
    process::{Child, Command, Stdio},
    sync::{
        Arc, Mutex, OnceLock, RwLock,
        atomic::{AtomicU8, AtomicU32, AtomicU64, Ordering::Relaxed},
    },
    time::{Duration, Instant},
};
use tokio::sync::mpsc::UnboundedSender;

pub const VOICE: u8 = 0;
pub const CAMERA: u8 = 1;
pub const SCREEN: u8 = 2;
pub const SOUND: u8 = 3; // the computer's own, beside a shared screen
const KINDS: usize = 4;
const AGAIN: u8 = 10; // these pieces are missing
const WHOLE: u8 = 11; // send a complete picture
const REPORT: u8 = 12;
/// Fits every network, with room for the encryption around it.
const PIECE: i32 = 1120;
const KEPT: usize = 1500;
/// A picture is shown this much later than it could be, so lost pieces can still arrive.
const PATIENCE: u32 = 120;
const MORE_PATIENCE: u32 = 260;
const GIVE_UP: Duration = Duration::from_millis(MORE_PATIENCE as u64);

#[derive(Debug)]
pub enum Happened {
    /// A new picture is in the file of this name.
    Frame(&'static str),
    Level(bool, f64),
    /// This kind stopped working. `mine` is what I send.
    Broke { mine: bool, kind: u8, why: String },
}
pub type Tell = UnboundedSender<Happened>;

/// The way to the other laptop, shared by all pipelines. The connection can be swapped mid-call.
#[derive(Default)]
pub struct Line {
    conn: RwLock<Option<Connection>>,
    call: AtomicU8,
    kept: [Mutex<VecDeque<(u16, Bytes)>>; KINDS],
    into: [Mutex<Option<gst_app::AppSrc>>; KINDS],
    whole: [Mutex<Option<gst::Element>>; KINDS],
    holes: [Mutex<Holes>; KINDS],
    got: AtomicU32,
    missed: AtomicU32,
    rough: AtomicU32, // pieces lost on the way here, of 1000, over the last seconds
    heard: AtomicU64, // milliseconds since `start`, when something last came in
    sent: AtomicU64,
    /// What the other side says about my packets: got, missed.
    theirs: Mutex<Option<(u32, u32)>>,
}

/// Pieces of a picture that should be here by now.
#[derive(Default)]
struct Holes {
    top: Option<u16>,
    open: Vec<Hole>,
}
struct Hole {
    seq: u16,
    since: Instant,
    asked: Option<Instant>,
}

impl Holes {
    /// Notes what came in. Gives how many pieces before it are missing.
    fn got(&mut self, seq: u16, now: Instant) -> u32 {
        let Some(top) = self.top else {
            self.top = Some(seq);
            return 0;
        };
        let ahead = seq.wrapping_sub(top) as i16;
        if ahead <= 0 {
            self.open.retain(|h| h.seq != seq);
            return 0;
        }
        self.top = Some(seq);
        // A very large step is a new beginning, not a loss.
        if ahead > 400 {
            self.open.clear();
            return 0;
        }
        let new = (1..ahead as u16).map(|n| Hole { seq: top.wrapping_add(n), since: now, asked: None });
        self.open.extend(new);
        ahead as u32 - 1
    }
    /// What to ask for now: after a moment, because pieces may only have changed places, and again when
    /// the answer had time to come.
    fn ask(&mut self, now: Instant, rtt: Duration) -> Vec<u16> {
        self.open.retain(|h| now - h.since < GIVE_UP);
        let ms = Duration::from_millis;
        self.open.iter_mut().filter(|h| match h.asked {
            None => now - h.since >= ms(8),
            Some(t) => now - t >= rtt + ms(15),
        }).take(60).map(|h| { h.asked = Some(now); h.seq }).collect()
    }
}

fn start() -> Instant {
    static S: OnceLock<Instant> = OnceLock::new();
    *S.get_or_init(Instant::now)
}

impl Line {
    pub fn set_conn(&self, c: Option<Connection>) {
        *self.conn.write().unwrap() = c;
    }
    pub fn set_call(&self, call: u64) {
        self.call.store(call as u8, Relaxed);
        self.heard.store(start().elapsed().as_millis() as u64, Relaxed);
        self.kept.iter().for_each(|k| k.lock().unwrap().clear());
        self.holes.iter().for_each(|h| *h.lock().unwrap() = Holes::default());
        *self.theirs.lock().unwrap() = None;
    }
    pub fn busy(&self) -> bool {
        self.into[CAMERA as usize].lock().unwrap().is_some() || self.into[SCREEN as usize].lock().unwrap().is_some()
    }
    /// How long nothing came in.
    pub fn silence(&self) -> Duration {
        start().elapsed().saturating_sub(Duration::from_millis(self.heard.load(Relaxed)))
    }

    fn send(&self, b: Bytes) {
        if let Some(c) = &*self.conn.read().unwrap() {
            self.sent.fetch_add(b.len() as u64, Relaxed);
            let _ = c.send_datagram(b);
        }
    }
    fn word(&self, kind: u8, rest: &[u8]) {
        let mut b = BytesMut::with_capacity(2 + rest.len());
        b.put_u8(kind);
        b.put_u8(self.call.load(Relaxed));
        b.put_slice(rest);
        self.send(b.freeze());
    }

    /// A packet from one of my pipelines.
    fn packet(&self, kind: u8, rtp: &[u8]) {
        let mut b = BytesMut::with_capacity(2 + rtp.len());
        b.put_u8(kind);
        b.put_u8(self.call.load(Relaxed));
        b.put_slice(rtp);
        let b = b.freeze();
        if (kind == CAMERA || kind == SCREEN) && rtp.len() > 4 {
            let mut k = self.kept[kind as usize].lock().unwrap();
            k.push_back((u16::from_be_bytes([rtp[2], rtp[3]]), b.clone()));
            if k.len() > KEPT {
                k.pop_front();
            }
        }
        self.send(b);
    }

    /// A datagram from the other laptop. Anything odd is dropped.
    pub fn arrived(&self, b: Bytes) {
        if b.len() < 2 || b[1] != self.call.load(Relaxed) {
            return;
        }
        self.heard.store(start().elapsed().as_millis() as u64, Relaxed);
        let (kind, rest) = (b[0], &b[2..]);
        match kind {
            VOICE..=SOUND => {
                if rest.len() < 12 {
                    return;
                }
                self.got.fetch_add(1, Relaxed);
                if kind == CAMERA || kind == SCREEN {
                    let missing = self.holes[kind as usize].lock().unwrap().got(u16::from_be_bytes([rest[2], rest[3]]), Instant::now());
                    self.missed.fetch_add(missing, Relaxed);
                }
                if let Some(src) = &*self.into[kind as usize].lock().unwrap() {
                    let _ = src.push_buffer(gst::Buffer::from_slice(b.slice(2..)));
                }
            }
            AGAIN => {
                let Some((&k, list)) = rest.split_first() else { return };
                if k as usize >= KINDS {
                    return;
                }
                let kept = self.kept[k as usize].lock().unwrap();
                for want in list.chunks_exact(2).take(64).map(|c| u16::from_be_bytes([c[0], c[1]])) {
                    if let Some((_, p)) = kept.iter().rev().find(|(s, _)| *s == want) {
                        self.send(p.clone());
                    }
                }
            }
            WHOLE => {
                if let Some(e) = rest.first().and_then(|k| self.whole.get(*k as usize)).and_then(|e| e.lock().unwrap().clone()) {
                    whole_picture(&e);
                }
            }
            REPORT if rest.len() == 8 => {
                let n = |i: usize| u32::from_be_bytes(rest[i..i + 4].try_into().unwrap());
                let mut t = self.theirs.lock().unwrap();
                let before = t.unwrap_or_default();
                *t = Some((before.0.saturating_add(n(0)), before.1.saturating_add(n(4))));
            }
            _ => {}
        }
    }

    /// Called every few milliseconds: asks again for pieces that got lost.
    pub fn chase(&self) {
        let rtt = self.conn.read().unwrap().as_ref().and_then(rtt).unwrap_or(Duration::from_millis(100));
        for kind in [CAMERA, SCREEN] {
            let want = self.holes[kind as usize].lock().unwrap().ask(Instant::now(), rtt);
            if !want.is_empty() {
                self.word(AGAIN, &[kind].into_iter().chain(want.iter().flat_map(|s| s.to_be_bytes())).collect::<Vec<u8>>());
            }
        }
    }

    fn report(&self) {
        let (got, missed) = (self.got.swap(0, Relaxed), self.missed.swap(0, Relaxed));
        if got + missed > 5 {
            self.rough.store((self.rough.load(Relaxed) * 7 + missed * 1000 / (got + missed)) / 8, Relaxed);
        }
        self.word(REPORT, &[got.to_be_bytes(), missed.to_be_bytes()].concat());
    }
}

fn rtt(c: &Connection) -> Option<Duration> {
    c.paths().iter().find(|p| p.is_selected()).map(|p| p.rtt())
}

fn whole_picture(encoder: &gst::Element) {
    if let Some(p) = encoder.static_pad("src") {
        p.send_event(gst_video::UpstreamForceKeyUnitEvent::builder().all_headers(true).build());
    }
}

/// A running pipeline that stops when it is let go.
pub struct Pipe {
    line: gst::Pipeline,
}
impl Drop for Pipe {
    fn drop(&mut self) {
        if let Some(b) = self.line.bus() {
            b.unset_sync_handler();
        }
        // A device has to be let go before it can be opened again, but a stuck one is not waited for.
        let (line, (done, wait)) = (self.line.clone(), std::sync::mpsc::channel());
        std::thread::spawn(move || {
            let _ = line.set_state(gst::State::Null);
            let _ = done.send(());
        });
        let _ = wait.recv_timeout(Duration::from_millis(1500));
    }
}

impl Pipe {
    fn new(text: &str) -> Result<Pipe> {
        let line = gst::parse::launch(text)?.downcast::<gst::Pipeline>().map_err(|_| anyhow!("not a pipeline"))?;
        // One clock and one beginning for all of them: taking out the echo compares the times of two pipelines.
        line.use_clock(Some(&gst::SystemClock::obtain()));
        line.set_start_time(gst::ClockTime::NONE);
        line.set_base_time(gst::ClockTime::from_nseconds(0));
        Ok(Pipe { line })
    }
    fn get(&self, name: &str) -> Result<gst::Element> {
        self.line.by_name(name).with_context(|| format!("no {name}"))
    }
    fn sink(&self, name: &str) -> Result<gst_app::AppSink> {
        self.get(name)?.downcast().map_err(|_| anyhow!("{name} isn't a sink"))
    }
    fn run(&self, tell: &Tell, mine: bool, kind: u8) -> Result<()> {
        let (tell, late) = (tell.clone(), tell.clone());
        self.line.bus().context("no bus")?.set_sync_handler(move |_, m| {
            match m.view() {
                gst::MessageView::Error(e) => {
                    log::warn!("{} {kind}: {} {:?}", if mine { "sending" } else { "receiving" }, e.error(), e.debug());
                    let _ = tell.send(Happened::Broke { mine, kind, why: e.error().to_string() });
                }
                gst::MessageView::Element(e) => {
                    if let Some(s) = e.structure().filter(|s| s.name() == "level")
                        && let Ok(l) = s.get::<gst::glib::ValueArray>("rms")
                        && let Some(db) = l.first().and_then(|v| v.get::<f64>().ok())
                    {
                        // -50 dB is a quiet room, -10 is loud.
                        let _ = tell.send(Happened::Level(mine, ((db + 50.) / 40.).clamp(0., 1.)));
                    }
                }
                _ => {}
            }
            gst::BusSyncReply::Drop
        });
        // Starting can take long when a device or the window manager doesn't answer, and nothing else may wait for it.
        let (line, tell) = (self.line.clone(), late);
        std::thread::spawn(move || {
            if line.set_state(gst::State::Playing).is_err() {
                let _ = tell.send(Happened::Broke { mine, kind, why: "it didn't start".into() });
            }
        });
        Ok(())
    }
}

/// Names go into the text of a pipeline, so they must not be able to end their quotes.
fn quoted(s: &str) -> String {
    format!("\"{}\"", s.replace('\\', "\\\\").replace('"', "\\\""))
}

fn to_line(sink: gst_app::AppSink, line: Arc<Line>, kind: u8) {
    sink.set_callbacks(
        gst_app::AppSinkCallbacks::builder()
            .new_sample(move |s| {
                let sample = s.pull_sample().map_err(|_| gst::FlowError::Eos)?;
                if let Some(m) = sample.buffer().and_then(|b| b.map_readable().ok()) {
                    line.packet(kind, &m);
                }
                Ok(gst::FlowSuccess::Ok)
            })
            .build(),
    );
}

fn to_board(sink: gst_app::AppSink, file: PathBuf, name: &'static str, tell: Tell) {
    let _ = std::fs::remove_file(&file);
    let mut board: Option<frames::Board> = None; // made with the first picture
    sink.set_callbacks(
        gst_app::AppSinkCallbacks::builder()
            .new_sample(move |s| {
                let sample = s.pull_sample().map_err(|_| gst::FlowError::Eos)?;
                let info = sample.caps().and_then(|c| gst_video::VideoInfo::from_caps(c).ok()).ok_or(gst::FlowError::NotNegotiated)?;
                let frame = sample.buffer().and_then(|b| gst_video::VideoFrameRef::from_buffer_ref_readable(b, &info).ok()).ok_or(gst::FlowError::Error)?;
                let plane = |i: u32| frame.plane_data(i).map(|d| (d, frame.plane_stride()[i as usize] as usize)).map_err(|_| gst::FlowError::Error);
                // A size that doesn't fit is skipped, not a reason to stop.
                if board.is_none() {
                    board = frames::Board::new(&file).map_err(|e| log::warn!("{name}: {e}")).ok();
                }
                let Some(board) = &mut board else { return Err(gst::FlowError::Error) };
                match board.put(info.width() as usize, info.height() as usize, [plane(0)?, plane(1)?, plane(2)?]) {
                    Ok(()) => drop(tell.send(Happened::Frame(name))),
                    Err(e) => log::warn!("{name}: {e}"),
                }
                Ok(gst::FlowSuccess::Ok)
            })
            .build(),
    );
}

/// Pictures that a picture sink may take: even sizes that fit the board.
fn fits() -> String {
    format!("video/x-raw,format=I420,width=[2,{}],height=[2,{}],pixel-aspect-ratio=1/1", frames::WIDEST, frames::TALLEST)
}

#[derive(Clone, Debug, Default, PartialEq)]
pub struct Choice {
    pub mic: String,
    pub speaker: String,
    pub camera: String,
}

/// What a screen to share is: the window manager's stream and its size.
#[derive(Clone, Debug, PartialEq)]
pub struct Shown {
    pub node: u32,
    pub width: u32,
    pub height: u32,
}

struct Picture {
    pipe: Pipe,
    encoder: gst::Element,
    size: Option<gst::Element>,
    step: usize,
}

/// Camera sizes, from best to least: width, height, pictures a second, and the kbit/s it takes.
const STEPS: [(i32, i32, i32, u32); 4] = [(1280, 720, 30, 1300), (854, 480, 25, 650), (640, 360, 20, 280), (320, 180, 12, 0)];

pub struct Media {
    line: Arc<Line>,
    tell: Tell,
    folder: PathBuf,
    pub choice: Choice,
    /// A laptop with few or slow cores sends smaller pictures from the start.
    modest: bool,
    ears: Option<Pipe>,
    mouth: Option<Pipe>,
    camera: Option<Picture>,
    screen: Option<Picture>,
    sound: Option<Pipe>,
    joining: Option<tokio::task::JoinHandle<()>>,
    recorder: Option<(Child, OwnedFd)>,
    seen: [Option<Pipe>; KINDS],
    rate: Rate,
    muted: bool,
}

impl Media {
    pub fn new(line: Arc<Line>, tell: Tell, folder: PathBuf, choice: Choice, modest: bool) -> Result<Media> {
        gst::init()?;
        Ok(Media { line, tell, folder, choice, modest, ears: None, mouth: None, camera: None, screen: None, sound: None, joining: None, recorder: None, seen: Default::default(), rate: Rate::new(modest), muted: false })
    }

    /// Starts talking and listening. A missing microphone is told about, and listening still works.
    pub fn talk(&mut self) {
        if let Err(e) = self.listen() {
            self.broke(false, VOICE, e);
        }
        if let Err(e) = self.speak() {
            self.broke(true, VOICE, e);
        }
    }
    /// The parts of a pipeline are all in the image, so this is a mistake of ours, not a missing device.
    fn broke(&self, mine: bool, kind: u8, e: anyhow::Error) {
        log::error!("{mine} {kind}: {e:#}");
    }

    fn listen(&mut self) -> Result<()> {
        self.ears = None;
        let out = match self.choice.speaker.as_str() {
            "pretend" => "fakesink sync=true".to_string(),
            d => format!("pulsesink buffer-time=60000 latency-time=10000 client-name=\"bmcOS call\" {}", if d.is_empty() { String::new() } else { format!("device={}", quoted(d)) }),
        };
        let p = Pipe::new(&format!(
            "appsrc name=in is-live=true do-timestamp=true format=time caps=\"application/x-rtp,media=audio,clock-rate=48000,encoding-name=OPUS,payload=97\" \
             ! rtpjitterbuffer latency=80 do-lost=true ! rtpopusdepay ! opusdec use-inband-fec=true plc=true ! audioconvert ! audioresample ! audio/x-raw,rate=48000,channels=1,format=S16LE \
             ! level interval=200000000 ! webrtcechoprobe name=echo ! audioconvert ! audioresample ! {out}"
        ))?;
        self.enter(&p, VOICE)?;
        p.run(&self.tell, false, VOICE)?;
        self.ears = Some(p);
        Ok(())
    }

    fn speak(&mut self) -> Result<()> {
        self.mouth = None;
        let from = match self.choice.mic.as_str() {
            "pretend" => "audiotestsrc is-live=true freq=440 volume=0.3".to_string(),
            d => format!("pulsesrc buffer-time=60000 latency-time=10000 client-name=\"bmcOS call\" {}", if d.is_empty() { String::new() } else { format!("device={}", quoted(d)) }),
        };
        let probe = if self.ears.is_some() { "echo-cancel=true probe=echo" } else { "echo-cancel=false" };
        let p = Pipe::new(&format!(
            "{from} ! audioconvert ! audioresample ! audio/x-raw,rate=48000,channels=1,format=S16LE ! webrtcdsp {probe} noise-suppression=true gain-control=true high-pass-filter=true \
             ! volume name=mute mute={} ! level interval=200000000 ! audioconvert ! opusenc name=opus bitrate=32000 frame-size=20 inband-fec=true packet-loss-percentage=5 audio-type=voice \
             ! rtpopuspay pt=97 ! appsink name=out sync=false buffer-list=false",
            self.muted
        ))?;
        to_line(p.sink("out")?, self.line.clone(), VOICE);
        p.run(&self.tell, true, VOICE)?;
        self.mouth = Some(p);
        Ok(())
    }

    pub fn mute(&mut self, on: bool) {
        self.muted = on;
        if let Some(m) = self.mouth.as_ref().and_then(|p| p.get("mute").ok()) {
            m.set_property("mute", on);
        }
    }

    fn enter(&self, p: &Pipe, kind: u8) -> Result<()> {
        let src: gst_app::AppSrc = p.get("in")?.downcast().map_err(|_| anyhow!("in isn't a source"))?;
        *self.line.into[kind as usize].lock().unwrap() = Some(src);
        Ok(())
    }

    pub fn camera(&mut self, on: bool) -> Result<()> {
        self.camera = None;
        *self.line.whole[CAMERA as usize].lock().unwrap() = None;
        if !on {
            return Ok(());
        }
        let step = self.rate.step(self.modest, true);
        let (w, h, fps, _) = STEPS[step];
        let kbps = self.rate.camera(self.screen.is_some());
        // Cameras give raw or JPEG pictures, whichever suits the size; decodebin takes both.
        let p = Pipe::new(&format!(
            "{} ! queue max-size-buffers=2 max-size-time=0 max-size-bytes=0 leaky=downstream ! videoconvert ! aspectratiocrop aspect-ratio=16/9 ! videorate skip-to-first=true ! videoscale ! capsfilter name=size caps=\"{}\" \
             ! tee name=t  t. ! queue max-size-buffers=1 leaky=downstream ! {} ! rtph264pay pt=96 mtu={PIECE} config-interval=-1 aggregate-mode=zero-latency ! appsink name=out sync=false buffer-list=false \
             t. ! queue max-size-buffers=1 leaky=downstream ! videoscale ! video/x-raw,format=I420,width=640,height=360 ! appsink name=self sync=false max-buffers=1 drop=true",
            self.eye()?,
            size(w, h, fps),
            encoder(kbps, false)
        ))?;
        self.camera = Some(self.send(p, CAMERA, Some("me"), step)?);
        Ok(())
    }

    fn eye(&self) -> Result<String> {
        Ok(match self.choice.camera.as_str() {
            "pretend" => "videotestsrc is-live=true pattern=ball motion=sweep horizontal-speed=7 ! video/x-raw,width=1280,height=720,framerate=30/1".into(),
            wanted => {
                let all = cameras();
                let c = all.iter().find(|c| c.id == wanted).or(all.first()).context("no camera")?;
                // Up to 720p: a weak laptop has better things to do than shrink a large picture.
                format!("{} ! capsfilter caps=\"image/jpeg,width=(int)[320,1280],height=(int)[240,960],framerate=(fraction)[10/1,60/1];video/x-raw,width=(int)[320,1280],height=(int)[240,960],framerate=(fraction)[10/1,60/1]\" ! decodebin", c.source)
            }
        })
    }

    fn send(&self, p: Pipe, kind: u8, own: Option<&'static str>, step: usize) -> Result<Picture> {
        let encoder = p.get("enc")?;
        to_line(p.sink("out")?, self.line.clone(), kind);
        if let Some(name) = own {
            to_board(p.sink("self")?, self.folder.join(name), name, self.tell.clone());
        }
        p.run(&self.tell, true, kind)?;
        *self.line.whole[kind as usize].lock().unwrap() = Some(encoder.clone());
        Ok(Picture { size: p.get("size").ok(), pipe: p, encoder, step })
    }

    pub fn screen(&mut self, what: Option<Shown>) -> Result<()> {
        self.screen = None;
        *self.line.whole[SCREEN as usize].lock().unwrap() = None;
        let Some(s) = what else { return Ok(()) };
        let (w, h) = shrink(s.width, s.height);
        let fps = if self.modest { 12 } else { 24 };
        let from = if s.node == 0 && cfg!(feature = "pretend") {
            "videotestsrc is-live=true pattern=smpte ! video/x-raw,width=1920,height=1080,framerate=30/1".to_string()
        } else {
            // Plain memory, not the graphics chip's own: that arrives black on some laptops. When nothing
            // moves the window manager sends nothing, so the last picture is repeated.
            format!("pipewiresrc path={} always-copy=true do-timestamp=true keepalive-time=500 ! video/x-raw,format=(string){{BGRx,BGRA,RGBx,RGBA}}", s.node)
        };
        let p = Pipe::new(&format!(
            "{from} ! queue max-size-buffers=1 max-size-time=0 max-size-bytes=0 leaky=downstream ! videorate skip-to-first=true ! video/x-raw,framerate={fps}/1 ! videoconvertscale add-borders=true \
             ! video/x-raw,format=I420,width={w},height={h},pixel-aspect-ratio=1/1 ! {} ! rtph264pay pt=96 mtu={PIECE} config-interval=-1 aggregate-mode=zero-latency ! appsink name=out sync=false buffer-list=false",
            encoder(self.rate.screen(), true)
        ))?;
        self.screen = Some(self.send(p, SCREEN, None, 0)?);
        Ok(())
    }

    fn quiet(&mut self) {
        self.sound = None;
        if let Some(j) = self.joining.take() {
            j.abort();
        }
        if let Some((mut c, _)) = self.recorder.take() {
            let _ = c.kill();
            let _ = c.wait();
        }
    }
    /// The computer's own sound, without this call in it.
    pub fn sound(&mut self, on: bool) -> Result<()> {
        self.quiet();
        if !on {
            return Ok(());
        }
        let from = if self.choice.mic == "pretend" {
            "audiotestsrc is-live=true wave=ticks".to_string()
        } else {
            // Joined to nothing at first; `patch` joins the apps to it.
            let mut c = Command::new("pw-record")
                .args(["--target", "0", "--raw", "--rate", "48000", "--channels", "2", "--format", "s16", "--latency", "20ms", "-P"])
                .arg(format!("{{ node.name = {} }}", patch::SHARE))
                .arg("-")
                .stdout(Stdio::piped())
                .spawn()
                .context("pw-record")?;
            let out: OwnedFd = c.stdout.take().context("no sound")?.into();
            let from = format!("fdsrc fd={} do-timestamp=true blocksize=3840 ! rawaudioparse use-sink-caps=false format=pcm pcm-format=s16le sample-rate=48000 num-channels=2", out.as_raw_fd());
            self.recorder = Some((c, out));
            from
        };
        let p = Pipe::new(&format!(
            "{from} ! audio/x-raw,channels=2 ! audioconvert ! audioresample ! audio/x-raw,rate=48000,channels=2 ! opusenc bitrate=128000 frame-size=20 audio-type=generic ! rtpopuspay pt=97 ! appsink name=out sync=false buffer-list=false"
        ))?;
        to_line(p.sink("out")?, self.line.clone(), SOUND);
        p.run(&self.tell, true, SOUND)?;
        self.sound = Some(p);
        if self.choice.mic != "pretend" {
            self.joining = Some(tokio::spawn(patch::keep()));
        }
        Ok(())
    }

    /// Shows, or stops showing, a picture the other side sends; the same for its computer sound.
    pub fn show(&mut self, kind: u8, on: bool) -> Result<()> {
        let k = kind as usize;
        if on == self.seen[k].is_some() {
            return Ok(());
        }
        *self.line.into[k].lock().unwrap() = None;
        self.seen[k] = None;
        if !on {
            return Ok(());
        }
        if kind == SOUND {
            let out = match self.choice.speaker.as_str() {
                "pretend" => "fakesink sync=true".to_string(),
                d => format!("pulsesink client-name=\"bmcOS call\" {}", if d.is_empty() { String::new() } else { format!("device={}", quoted(d)) }),
            };
            let p = Pipe::new(&format!(
                "appsrc name=in is-live=true do-timestamp=true format=time caps=\"application/x-rtp,media=audio,clock-rate=48000,encoding-name=OPUS,payload=97\" \
                 ! rtpjitterbuffer latency=120 do-lost=true ! rtpopusdepay ! opusdec plc=true ! audioconvert ! audioresample ! {out}"
            ))?;
            self.enter(&p, SOUND)?;
            p.run(&self.tell, false, SOUND)?;
            self.seen[k] = Some(p);
            return Ok(());
        }
        let name = if kind == CAMERA { "them" } else { "screen" };
        let p = Pipe::new(&format!(
            "appsrc name=in is-live=true do-timestamp=true format=time caps=\"application/x-rtp,media=video,clock-rate=90000,encoding-name=H264,payload=96\" \
             ! rtpjitterbuffer name=wait latency={PATIENCE} do-lost=true ! rtph264depay request-keyframe={} ! h264parse ! avdec_h264 max-threads=2 thread-type=slice \
             ! videoconvertscale ! {} ! appsink name=self sync=false max-buffers=1 drop=true",
            kind == SCREEN, // the camera's picture mends itself
            fits()
        ))?;
        to_board(p.sink("self")?, self.folder.join(name), name, self.tell.clone());
        // The pipeline asks its source for a complete picture when it has none; pass that on.
        let line = self.line.clone();
        p.get("in")?.static_pad("src").context("no pad")?.add_probe(gst::PadProbeType::EVENT_UPSTREAM, {
            let asked = Mutex::new(None::<Instant>);
            move |_, info| {
                let Some(gst::PadProbeData::Event(e)) = &info.data else { return gst::PadProbeReturn::Ok };
                if gst_video::UpstreamForceKeyUnitEvent::parse(e).is_ok() {
                    let mut a = asked.lock().unwrap();
                    if a.is_none_or(|t| t.elapsed() > Duration::from_millis(1500)) {
                        *a = Some(Instant::now());
                        line.word(WHOLE, &[kind]);
                    }
                }
                gst::PadProbeReturn::Ok
            }
        });
        self.enter(&p, kind)?;
        p.run(&self.tell, false, kind)?;
        *self.line.holes[k].lock().unwrap() = Holes::default();
        self.line.word(WHOLE, &[kind]);
        self.seen[k] = Some(p);
        Ok(())
    }

    /// Every half second: tells the other side how it went, and fits what I send to what gets through.
    /// Gives true when the connection is having a hard time.
    pub fn tick(&mut self) -> bool {
        self.line.report();
        for kind in [CAMERA, SCREEN] {
            // The first picture has to be a complete one. Asking for it can get lost too.
            if self.seen[kind as usize].is_some() && !self.folder.join(if kind == CAMERA { "them" } else { "screen" }).exists() {
                self.line.word(WHOLE, &[kind]);
            }
        }
        let theirs = self.line.theirs.lock().unwrap().take();
        let sent = self.line.sent.swap(0, Relaxed);
        let (rtt, room) = match &*self.line.conn.read().unwrap() {
            Some(c) => (rtt(c), c.datagram_send_buffer_space()),
            None => (None, 0),
        };
        let poor = self.rate.learn(theirs, rtt, room, sent, self.camera.is_some() || self.screen.is_some());
        if let Some(p) = &self.screen {
            p.encoder.set_property("bitrate", self.rate.screen());
        }
        if let Some(p) = &self.camera {
            p.encoder.set_property("bitrate", self.rate.camera(self.screen.is_some()));
            let step = self.rate.step(self.modest, self.screen.is_none());
            // Up only with room to spare, so it doesn't jump back and forth.
            if step != p.step && (step > p.step || self.rate.camera(self.screen.is_some()) > STEPS[step].3 * 5 / 4) {
                let (w, h, fps, _) = STEPS[step];
                if let (Some(s), Ok(caps)) = (&p.size, size(w, h, fps).parse::<gst::Caps>()) {
                    s.set_property("caps", caps);
                    self.camera.as_mut().unwrap().step = step;
                }
            }
        }
        // On a bad connection pictures come a little later, but whole.
        let wait = if self.line.rough.load(Relaxed) > 20 { MORE_PATIENCE } else { PATIENCE };
        for p in self.seen.iter().flatten() {
            if let Ok(w) = p.get("wait")
                && w.property::<u32>("latency") != wait
            {
                w.set_property("latency", wait);
            }
        }
        if let Some(o) = self.mouth.as_ref().and_then(|p| p.get("opus").ok()) {
            o.set_property("packet-loss-percentage", ((self.rate.loss * 100.) as i32).clamp(3, 40));
        }
        poor
    }

    /// After choosing other devices.
    pub fn choose(&mut self, c: Choice) {
        let old = std::mem::replace(&mut self.choice, c);
        if old.speaker != self.choice.speaker {
            if let Err(e) = self.listen() {
                self.broke(false, VOICE, e);
            }
            if self.seen[SOUND as usize].is_some() {
                let _ = self.show(SOUND, false).and_then(|()| self.show(SOUND, true));
            }
        }
        if (old.mic != self.choice.mic || old.speaker != self.choice.speaker)
            && let Err(e) = self.speak()
        {
            self.broke(true, VOICE, e);
        }
        if old.camera != self.choice.camera
            && self.camera.is_some()
            && let Err(e) = self.camera(true)
        {
            self.broke(true, CAMERA, e);
        }
    }

    /// Lets go of what broke, so its light goes off. False when it was gone already.
    pub fn stop(&mut self, mine: bool, kind: u8) -> bool {
        let there = match (mine, kind) {
            (true, VOICE) => self.mouth.is_some(),
            (true, CAMERA) => self.camera.is_some(),
            (true, SCREEN) => self.screen.is_some(),
            (true, _) => self.sound.is_some(),
            (false, VOICE) => self.ears.is_some(),
            (false, k) => self.seen[k as usize].is_some(),
        };
        match (mine, kind) {
            (true, VOICE) => self.mouth = None,
            (true, CAMERA) => self.camera = None,
            (true, SCREEN) => self.screen = None,
            (true, _) => self.quiet(),
            (false, VOICE) => self.ears = None,
            (false, k) => self.seen[k as usize] = None,
        }
        there
    }

    #[cfg(feature = "pretend")]
    pub fn told(&self) -> String {
        let step = self.camera.as_ref().map(|c| STEPS[c.step].1);
        format!("rate {} loss {:.2} camera {step:?} pipes {}", self.rate.total, self.rate.loss, self.camera.as_ref().map_or(0, |c| c.pipe.line.children().len()))
    }
}

impl Drop for Media {
    fn drop(&mut self) {
        self.quiet();
        self.line.into.iter().for_each(|i| *i.lock().unwrap() = None);
        self.line.whole.iter().for_each(|i| *i.lock().unwrap() = None);
        for f in ["me", "them", "screen"] {
            let _ = std::fs::remove_file(self.folder.join(f));
        }
    }
}

fn size(w: i32, h: i32, fps: i32) -> String {
    format!("video/x-raw,format=I420,width={w},height={h},pixel-aspect-ratio=1/1,framerate={fps}/1")
}

fn encoder(kbps: u32, text: bool) -> String {
    // Letters on a shared screen need a little more care than faces.
    let preset = if text { "superfast" } else { "ultrafast" };
    // A camera picture mends itself bit by bit every few seconds, without one large picture that gets lost again.
    let (keys, mend) = if text { (600, false) } else { (75, true) };
    format!("x264enc name=enc tune=zerolatency speed-preset={preset} bitrate={kbps} vbv-buf-capacity=400 key-int-max={} intra-refresh={} bframes=0 aud=false ! video/x-h264,profile=constrained-baseline,stream-format=byte-stream", keys, mend)
}

/// The size a screen is sent in: whole, unless it is larger than the board.
fn shrink(w: u32, h: u32) -> (u32, u32) {
    let (w, h) = (w.clamp(16, 16384) as f64, h.clamp(16, 16384) as f64);
    let by = (frames::WIDEST as f64 / w).min(1080. / h).min(1.);
    let even = |v: f64| ((v * by).round() as u32 & !1).max(16);
    (even(w), even(h))
}

/// How much to send, in kbit/s. It grows while everything arrives and shrinks when it doesn't.
struct Rate {
    total: u32,
    most: u32,
    loss: f64,
    least_rtt: Option<Duration>,
    held: u32,
}

impl Rate {
    fn new(modest: bool) -> Rate {
        Rate { total: if modest { 700 } else { 1200 }, most: if modest { 3000 } else { 6000 }, loss: 0., least_rtt: None, held: 0 }
    }
    fn learn(&mut self, theirs: Option<(u32, u32)>, rtt: Option<Duration>, room: usize, sent: u64, busy: bool) -> bool {
        if let Some((got, missed)) = theirs
            && got + missed > 5
        {
            self.loss = self.loss * 0.5 + 0.5 * missed as f64 / (got + missed) as f64;
        }
        let least = match (self.least_rtt, rtt) {
            (Some(a), Some(b)) => a.min(b),
            (a, b) => a.or(b).unwrap_or_default(),
        };
        self.least_rtt = (!least.is_zero()).then_some(least);
        let slow = rtt.is_some_and(|r| r > least + Duration::from_millis(180));
        let full = room < net::LATE / 2;
        self.held = self.held.saturating_sub(1);
        if self.loss > 0.12 || slow || full {
            if self.held == 0 {
                // Losses alone aren't cured by sending next to nothing.
                self.total = (self.total * 7 / 10).max(if slow || full { 150 } else { 300.min(self.total) });
                self.held = 2;
            }
        } else if self.held == 0 && self.loss < 0.04 && busy && sent * 16 / 1000 > self.total as u64 / 3 {
            // Only what is really used says there is room for more. `sent` is half a second of bytes.
            self.total = (self.total * 108 / 100 + 20).min(self.most);
        }
        self.loss > 0.15 || slow || self.total <= 200
    }
    fn screen(&self) -> u32 {
        self.total * 3 / 4
    }
    fn camera(&self, shared: bool) -> u32 {
        (if shared { self.total / 4 } else { self.total }).min(2500)
    }
    fn step(&self, modest: bool, alone: bool) -> usize {
        let have = self.camera(!alone);
        let best = if modest { 1 } else { 0 };
        STEPS.iter().position(|s| have >= s.3).unwrap_or(STEPS.len() - 1).max(best)
    }
}

#[derive(serde::Serialize, Clone, Debug)]
pub struct Device {
    pub id: String,
    pub name: String,
    #[serde(skip)]
    source: String,
}

/// Cameras plugged in or built in. A phone used as a webcam shows up here too, whichever way it comes in.
pub fn cameras() -> Vec<Device> {
    let m = gst::DeviceMonitor::new();
    m.add_filter(Some("Video/Source"), None);
    if m.start().is_err() {
        return vec![];
    }
    let mut out: Vec<Device> = vec![];
    for d in m.devices() {
        let p = d.properties();
        let text = |k: &str| p.as_ref().and_then(|p| p.get::<String>(k).ok()).unwrap_or_default();
        // Screens being shown to someone are video sources as well, but not cameras.
        let (path, node) = (text("api.v4l2.path"), text("node.name"));
        let path = if path.is_empty() { text("device.path") } else { path };
        let source = if !path.is_empty() {
            format!("v4l2src device={}", quoted(&path))
        } else if !node.is_empty() && !node.starts_with("kwin") {
            format!("pipewiresrc target-object={} do-timestamp=true", quoted(&node))
        } else {
            continue;
        };
        let id = if path.is_empty() { node } else { path };
        if !out.iter().any(|o| o.id == id) {
            out.push(Device { id, name: d.display_name().to_string(), source });
        }
    }
    m.stop();
    out
}

/// (microphones, speakers), as the sound system names them.
pub fn sounds() -> (Vec<Device>, Vec<Device>) {
    let find = |class: &str| {
        let m = gst::DeviceMonitor::new();
        m.add_filter(Some(class), None);
        if m.start().is_err() {
            return vec![];
        }
        let mut out: Vec<Device> = vec![];
        for d in m.devices() {
            let id = d.properties().and_then(|p| p.get::<String>("node.name").ok()).unwrap_or_default();
            // "Monitor" is what the speakers play, not a microphone.
            let watching = d.properties().and_then(|p| p.get::<String>("device.class").ok()).is_some_and(|c| c == "monitor") || (class == "Audio/Source" && d.display_name().starts_with("Monitor of "));
            if id.is_empty() || watching || id.ends_with(".monitor") || out.iter().any(|o| o.id == id) {
                continue;
            }
            out.push(Device { id, name: d.display_name().to_string(), source: String::new() });
        }
        m.stop();
        out
    };
    (find("Audio/Source"), find("Audio/Sink"))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn screens_keep_their_shape() {
        assert_eq!(shrink(1920, 1080), (1920, 1080));
        assert_eq!(shrink(3840, 2160), (1920, 1080));
        assert_eq!(shrink(1080, 1920), (608, 1080));
        assert_eq!(shrink(801, 601), (800, 600));
        assert_eq!(shrink(0, 0), (16, 16));
    }

    #[test]
    fn the_rate_follows_the_connection() {
        let ms = Duration::from_millis;
        let mut r = Rate::new(false);
        for _ in 0..60 {
            r.learn(Some((200, 0)), Some(ms(20)), net::LATE, r.total as u64 * 1000 / 16, true);
        }
        assert_eq!(r.total, r.most);
        for _ in 0..12 {
            r.learn(Some((70, 30)), Some(ms(20)), net::LATE, 1_000_000, true);
        }
        assert!(r.total < 1200, "{}", r.total);
        assert!(r.step(false, true) >= 1);
        let was = r.total;
        r.loss = 0.;
        r.held = 0;
        r.learn(Some((100, 0)), Some(ms(20)), net::LATE, 0, true);
        assert_eq!(r.total, was, "nothing sent proves nothing");
        r.learn(Some((100, 0)), Some(ms(400)), net::LATE, 1_000_000, true);
        assert!(r.total < was, "a queue somewhere means too much is sent");
        for _ in 0..200 {
            r.learn(None, None, 0, 0, true);
        }
        assert_eq!(r.total, 150);
        assert!(Rate::new(true).step(true, true) >= 1);
    }

    #[test]
    fn missing_pieces_are_asked_for() {
        let ms = Duration::from_millis;
        let (mut h, t) = (Holes::default(), Instant::now());
        assert_eq!([65533, 65534, 1, 0].map(|s| h.got(s, t)), [0, 0, 2, 0]);
        assert!(h.ask(t + ms(2), ms(30)).is_empty(), "they may only have changed places");
        assert_eq!(h.ask(t + ms(9), ms(30)), [65535]);
        assert!(h.ask(t + ms(20), ms(30)).is_empty());
        assert_eq!(h.ask(t + ms(60), ms(30)), [65535]);
        assert!(h.ask(t + GIVE_UP, ms(30)).is_empty());
        assert_eq!(h.got(20000, t), 0, "a new beginning");
    }

    #[test]
    fn a_name_stays_inside_its_quotes() {
        assert_eq!(quoted(r#"a" ! filesink location="/x"#), r#""a\" ! filesink location=\"/x""#);
    }
}
