//! "Phone camera": a camera every app can use (v4l2loopback), and the box where a phone's video is unpacked.

use std::fs::{File, OpenOptions};
use std::io::{self, Read, Seek, Write};
use std::os::fd::AsRawFd;
use std::os::unix::process::CommandExt;
use std::process::{Child, Command, Stdio};
use std::sync::{Arc, Condvar, Mutex};
use std::time::{Duration, Instant};

pub const NAME: &str = "Phone camera";
pub const W: u32 = 1280;
pub const H: u32 = 720;
pub const FRAME: usize = (W * H * 3 / 2) as usize;

// From v4l2loopback.h (0.15) and linux/videodev2.h.
#[repr(C)]
struct Config { output: i32, unused: i32, label: [u8; 32], min_w: u32, max_w: u32, min_h: u32, max_h: u32, buffers: i32, openers: i32, debug: i32, all_caps: i32 }
const ADD: libc::c_ulong = 0x4048_7e01;
const REMOVE: libc::c_ulong = 0x4004_7e02;
const SET_FORMAT: libc::c_ulong = 0xc0d0_5605;
const SET_PACE: libc::c_ulong = 0xc0cc_5616;

fn ioctl<T>(f: &File, what: libc::c_ulong, v: *mut T) -> io::Result<i32> {
    let r = unsafe { libc::ioctl(f.as_raw_fd(), what as _, v) };
    if r < 0 { Err(io::Error::last_os_error()) } else { Ok(r) }
}

struct Device { file: File, number: Option<i32> }

impl Device {
    fn open() -> io::Result<Device> {
        // For tests: a plain file that always holds the newest picture.
        if let Some(p) = std::env::var_os("BMC_PHONE_CAMERA") { return Ok(Device { file: OpenOptions::new().write(true).create(true).truncate(false).open(p)?, number: None }); }
        let door = OpenOptions::new().read(true).write(true).open("/dev/v4l2loopback")?;
        let number = match left_over() { Some(n) => n, None => {
            let mut label = [0; 32];
            label[..NAME.len()].copy_from_slice(NAME.as_bytes());
            let mut c = Config { output: -1, unused: -1, label, min_w: 0, max_w: 0, min_h: 0, max_h: 0, buffers: 4, openers: 0, debug: 0, all_caps: 0 };
            ioctl(&door, ADD, &mut c)?
        } };
        let mut d = Device { file: door, number: Some(number) };
        // The system makes the file for it a moment later.
        let until = Instant::now() + Duration::from_secs(3);
        let file = loop {
            match OpenOptions::new().read(true).write(true).open(format!("/dev/video{number}")) {
                Ok(f) => break f,
                Err(_) if Instant::now() < until => std::thread::sleep(Duration::from_millis(50)),
                Err(e) => return Err(e),
            }
        };
        d.file = file;
        let mut f = [0u32; 52];
        // type, padding, then width, height, YU12, no interlacing, bytes in a line, bytes in all, sRGB.
        f[..9].copy_from_slice(&[2, 0, W, H, u32::from_le_bytes(*b"YU12"), 1, W, FRAME as u32, 8]);
        ioctl(&d.file, SET_FORMAT, f.as_mut_ptr())?;
        if (f[2], f[3], f[7]) != (W, H, FRAME as u32) { return Err(io::ErrorKind::Unsupported.into()); }
        let mut p = [0u32; 51];
        p[0] = 2; p[3] = 1; p[4] = 30;
        let _ = ioctl(&d.file, SET_PACE, p.as_mut_ptr());
        Ok(d)
    }
    fn show(&mut self, frame: &[u8]) -> io::Result<()> {
        if self.number.is_none() { self.file.rewind()?; }
        match self.file.write(frame)? { FRAME => Ok(()), _ => Err(io::ErrorKind::WriteZero.into()) }
    }
}
impl Drop for Device {
    fn drop(&mut self) {
        let Some(n) = self.number else { return };
        // Closed first: a camera in use can't be taken away. If an app still has it, it stays without a picture and is used again next time.
        if let Ok(null) = File::open("/dev/null") { self.file = null; }
        if let Ok(door) = OpenOptions::new().read(true).write(true).open("/dev/v4l2loopback") {
            let _ = ioctl(&door, REMOVE, n as usize as *mut u32);   // the number itself, not where it is
        }
    }
}
fn left_over() -> Option<i32> {
    std::fs::read_dir("/sys/devices/virtual/video4linux").ok()?.flatten().find_map(|e| {
        (std::fs::read_to_string(e.path().join("name")).ok()?.trim() == NAME).then(|| e.file_name().to_str()?.strip_prefix("video")?.parse().ok())?
    })
}

// ---- what the camera shows

struct Now { frame: Option<Vec<u8>>, waiting: Vec<u8>, off: bool, shown: u32, problem: Option<String> }
/// The newest picture. Pictures nobody had time for are left out, so it never runs behind.
#[derive(Clone)]
pub struct Screen(Arc<(Mutex<Now>, Condvar)>);

impl Screen {
    pub fn open() -> io::Result<Screen> {
        let mut device = Device::open()?;
        let mut black = vec![16; FRAME];
        black[(W * H) as usize..].fill(128);
        let s = Screen(Arc::new((Mutex::new(Now { frame: None, waiting: black.clone(), off: false, shown: 0, problem: None }), Condvar::new())));
        let me = s.clone();
        device.show(&black)?;
        std::thread::spawn(move || {
            let (mut last, mut at) = (black, None::<Instant>);
            loop {
                let mut n = me.0 .1.wait_timeout_while(me.0 .0.lock().unwrap(), Duration::from_millis(200), |n| n.frame.is_none() && !n.off).unwrap().0;
                if n.off { return; }
                if let Some(f) = n.frame.take() { last = f; at = Some(Instant::now()); n.shown += 1; }
                else if at.is_some_and(|a| a.elapsed() > Duration::from_secs(3)) || at.is_none() { last.clone_from(&n.waiting); at = None; }
                drop(n);
                // Also without news: an app that starts looking now gets a picture right away.
                if let Err(e) = device.show(&last) { me.0 .0.lock().unwrap().problem = Some(e.to_string()); return; }
            }
        });
        Ok(s)
    }
    pub fn show(&self, f: Vec<u8>) { self.0 .0.lock().unwrap().frame = Some(f); self.0 .1.notify_one(); }
    pub fn waiting(&self, f: Vec<u8>) { self.0 .0.lock().unwrap().waiting = f; }
    pub fn shown(&self) -> u32 { std::mem::take(&mut self.0 .0.lock().unwrap().shown) }
    pub fn broken(&self) -> bool { self.0 .0.lock().unwrap().problem.is_some() }
    pub fn off(&self) { self.0 .0.lock().unwrap().off = true; self.0 .1.notify_one(); }
}

// ---- unpacking

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Kind { H264, Vp8, Jpeg }

/// ffmpeg in a box of its own: no network, none of the person's files, not much memory.
pub struct Unpacker { child: Child, pub to: Option<std::process::ChildStdin>, kind: Kind, count: u64 }

impl Unpacker {
    pub fn start(kind: Kind, mut each: impl FnMut(Vec<u8>) + Send + 'static) -> io::Result<Unpacker> {
        let mut c = Command::new("bwrap");
        c.args(["--unshare-all", "--die-with-parent", "--new-session", "--clearenv", "--ro-bind", "/usr", "/usr", "--symlink", "usr/lib", "/lib", "--symlink", "usr/lib64", "/lib64", "--symlink", "usr/bin", "/bin",
            "--ro-bind-try", "/etc/alternatives", "/etc/alternatives", "--ro-bind-try", "/etc/ld.so.cache", "/etc/ld.so.cache", "--dev", "/dev", "--proc", "/proc", "--cap-drop", "ALL", "--", "/usr/bin/ffmpeg"]);
        c.args(["-hide_banner", "-loglevel", "fatal", "-nostdin", "-max_pixels", "4194304", "-probesize", "32", "-analyzeduration", "0", "-fflags", "nobuffer", "-flags", "low_delay", "-threads", "1"]);
        c.args(match kind { Kind::H264 => ["-f", "h264"], Kind::Vp8 => ["-f", "ivf"], Kind::Jpeg => ["-f", "mjpeg"] });
        c.args(["-i", "pipe:0", "-fps_mode", "passthrough", "-filter_threads", "1", "-vf", "scale=1280:720:force_original_aspect_ratio=decrease:flags=bilinear:out_range=tv:out_color_matrix=bt601,pad=1280:720:(ow-iw)/2:(oh-ih)/2",
            "-f", "rawvideo", "-pix_fmt", "yuv420p", "-flush_packets", "1", "pipe:1"]);
        c.stdin(Stdio::piped()).stdout(Stdio::piped()).stderr(if std::env::var_os("BMC_PHONE_LOUD").is_some() { Stdio::inherit() } else { Stdio::null() });
        unsafe { c.pre_exec(|| {
            let r = libc::rlimit { rlim_cur: 1 << 30, rlim_max: 1 << 30 };
            libc::setrlimit(libc::RLIMIT_AS, &r);
            Ok(())
        }); }
        let mut child = c.spawn()?;
        let mut from = child.stdout.take().unwrap();
        let to = child.stdin.take();
        std::thread::spawn(move || loop {
            let mut f = vec![0; FRAME];
            if from.read_exact(&mut f).is_err() { return; }
            each(f);
        });
        let mut u = Unpacker { child, to, kind, count: 0 };
        if kind == Kind::Vp8 {
            let mut h = b"DKIF\0\0\x20\0VP80".to_vec();
            h.extend((W as u16).to_le_bytes()); h.extend((H as u16).to_le_bytes());
            h.extend(30u32.to_le_bytes()); h.extend(1u32.to_le_bytes()); h.extend([0; 8]);
            u.to.as_mut().unwrap().write_all(&h)?;
        }
        Ok(u)
    }
    pub fn give(&mut self, frame: &[u8]) -> io::Result<()> {
        let to = self.to.as_mut().ok_or(io::ErrorKind::BrokenPipe)?;
        let mut b = Vec::with_capacity(frame.len() + 12);
        if self.kind == Kind::Vp8 { b.extend((frame.len() as u32).to_le_bytes()); b.extend(self.count.to_le_bytes()); }
        b.extend(frame);
        // "The next picture starts here", so ffmpeg doesn't wait for it before showing this one.
        if self.kind == Kind::H264 { b.extend([0, 0, 0, 1, 9, 0xf0]); }
        self.count += 1;
        to.write_all(&b)
    }
}
impl Drop for Unpacker { fn drop(&mut self) { self.to = None; let _ = self.child.kill(); let _ = self.child.wait(); } }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn matches_the_kernels_words() { assert_eq!(std::mem::size_of::<Config>(), 72); }
}
