//! Turns a file into the 2568 numbers the model was trained on: the "EMBER feature version 3" of the EMBER2024 project
//! (Apache-2.0, github.com/FutureComputing4AI/EMBER2024), rewritten so it runs without Python.
//! tests/compare.py checks these numbers against the original.

use crate::pe::{Name, Pe};
use crate::sign;
use regex::bytes::{RegexSet, RegexSetBuilder};
use std::collections::HashSet;
use std::sync::OnceLock;

pub const DIM: usize = 7 + 256 + 256 + 177 + 74 + 224 + 1282 + 129 + 34 + 33 + 8 + 88;

pub fn murmur3(key: &[u8]) -> i32 {
    let (c1, c2) = (0xcc9e_2d51u32, 0x1b87_3593u32);
    let mut h = 0u32;
    let mut it = key.chunks_exact(4);
    for c in &mut it {
        let k = u32::from_le_bytes(c.try_into().unwrap()).wrapping_mul(c1).rotate_left(15).wrapping_mul(c2);
        h = (h ^ k).rotate_left(13).wrapping_mul(5).wrapping_add(0xe654_6b64);
    }
    let r = it.remainder();
    if !r.is_empty() {
        let k = r.iter().rev().fold(0u32, |k, &b| k << 8 | b as u32);
        h ^= k.wrapping_mul(c1).rotate_left(15).wrapping_mul(c2);
    }
    h ^= key.len() as u32;
    h = (h ^ h >> 16).wrapping_mul(0x85eb_ca6b);
    h = (h ^ h >> 13).wrapping_mul(0xc2b2_ae35);
    (h ^ h >> 16) as i32
}

/// scikit-learn's FeatureHasher
struct Hasher { v: Vec<f64>, signed: bool }
impl Hasher {
    fn new(n: usize, signed: bool) -> Self { Hasher { v: vec![0.; n], signed } }
    fn add(&mut self, key: &[u8], value: f64) {
        let h = murmur3(key);
        let i = (h as i64).unsigned_abs() as usize % self.v.len();
        self.v[i] += if self.signed && h < 0 { -value } else { value };
    }
    fn to(self, out: &mut Vec<f32>) { out.extend(self.v.iter().map(|&x| x as f32)); }
}

pub fn counts(d: &[u8]) -> [u64; 256] {
    // Four tables, so runs of one byte don't wait for each other.
    let mut t = [[0u64; 256]; 4];
    let mut it = d.chunks_exact(4);
    for c in &mut it { for k in 0..4 { t[k][c[k] as usize] += 1; } }
    for &b in it.remainder() { t[0][b as usize] += 1; }
    std::array::from_fn(|i| t[0][i] + t[1][i] + t[2][i] + t[3][i])
}
fn entropy(c: &[u64], n: u64) -> f64 {
    if n == 0 { return 0.; }
    -c.iter().filter(|&&x| x > 0).map(|&x| { let p = x as f64 / n as f64; p * p.log2() }).sum::<f64>()
}
fn entropy_of(d: &[u8]) -> f64 { entropy(&counts(d), d.len() as u64) }

fn byte_entropy(d: &[u8], out: &mut Vec<f32>) {
    let mut t = [[0i64; 16]; 16];
    let half = |b: &[u8]| { let mut c = [0u32; 16]; for &x in b { c[(x >> 4) as usize] += 1; } c };
    let mut add = |c: [u32; 16]| {
        let mut h = 0f32;
        for &n in &c { if n > 0 { let p = n as f32 / 2048.; h += -p * p.log2(); } }
        let bin = ((h * 2. * 2.) as i32).clamp(0, 15) as usize;
        for k in 0..16 { t[bin][k] += c[k] as i64; }
    };
    if d.len() < 2048 {
        add(half(d));
    } else {
        let mut before = half(&d[..1024]);
        for b in d[1024..].chunks_exact(1024) {
            let now = half(b);
            add(std::array::from_fn(|i| before[i] + now[i]));
            before = now;
        }
    }
    let sum = t.iter().flatten().sum::<i64>() as f32;
    out.extend(t.iter().flatten().map(|&x| x as f32 / sum));
}

/// The words looked for in readable text, in the order the model knows them (sorted by their names there).
fn words() -> &'static RegexSet {
    static W: OnceLock<RegexSet> = OnceLock::new();
    W.get_or_init(|| {
        let mut list: Vec<(&str, String)> = vec![];
        let mut add = |name, re: &str| list.push((name, re.to_string()));
        add("url", r"\b(?:http|https|ftp)://[a-zA-Z0-9\-._~:?#\[\]@!$&'()*+,;=]+");
        add("ipv4_addr", r"\b(?:(?:25[0-5]|2[0-4][0-9]|[01]?[0-9][0-9]?)\.){3}(?:25[0-5]|2[0-4][0-9]|[01]?[0-9][0-9]?)\b");
        add("ipv6_addr", r"\b(?:[A-Fa-f0-9]{1,4}:){7}[A-Fa-f0-9]{1,4}\b|\b(?:[A-Fa-f0-9]{1,4}:){1,7}:\b|\b:[A-Fa-f0-9]{1,4}(?::[A-Fa-f0-9]{1,4}){1,6}\b");
        add("mac_addr", r"\b(?:[0-9A-Fa-f]{2}[:-]){5}(?:[0-9A-Fa-f]{2})\b");
        add("email_addr", r"\b(?:[0-9A-Fa-f]{2}[:-]){5}(?:[0-9A-Fa-f]{2})\b");
        add("btc_wallet", r"[13][a-km-zA-HJ-NP-Z1-9]{25,34}");
        add("file_path", r"\bC:/");
        add("dos_msg", "!This program ");
        add("registry_key", r"\b(?:KHEY_|KHLM|HKCU)");
        for w in ["/dev/", "/proc/", "/bin/", "/usr/", "/tmp/", "/URI", "/FlateDecode", "/EmbeddedFile", "Invoke-Expression", "Invoke-Command", "Start-process", "crypt"] { add(w, w); }
        add("base64string", r"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789\+/");
        for w in ["html", "javascript", "<script", "powershell", "http://", "https://", "cookie", "internet", "download", "connect", "base64", "encode", "decode",
            "cache", "certificate", "clipboard", "command", "create", "debug", "delete", "desktop", "directory", "disk", "environment", "enum", "exit", "file", "hostname",
            "install", "hidden", "keyboard", "memory", "module", "mutex", "password", "privilege", "process", "remote", "resource", "security", "service", "shell",
            "snapshot", "system", "thread", "token", "wallet", "window"] { add(w, &format!("(?i){w}")); }
        for (name, re) in [(".click(", ".click"), ("onlick", "onclick"), ("get", "GET /"), ("post", "POST /"), ("http", "HTTP/"), ("ftp", "ftp:"), ("useragent", "User-Agent")] {
            add(name, &format!("(?i){re}"));
        }
        list.sort_by(|a, b| a.0.cmp(b.0));
        assert_eq!(list.len(), 77);
        RegexSetBuilder::new(list.iter().map(|l| l.1.as_str())).unicode(false).size_limit(64 << 20).dfa_size_limit(32 << 20).build().unwrap()
    })
}

fn strings(d: &[u8], out: &mut Vec<f32>) {
    let set = words();
    let mut found = vec![0f32; set.len()];
    let mut dist = [0u64; 96];
    let (mut n, mut total) = (0u64, 0u64);
    let mut from = None;
    let mut take = |s: &[u8]| {
        if s.len() < 5 { return; }
        n += 1;
        total += s.len() as u64;
        for &b in s { dist[(b - 0x20) as usize] += 1; }
        for i in set.matches(s).iter() { found[i] += 1.; }
    };
    for (i, &b) in d.iter().enumerate() {
        let ok = (0x20..=0x7f).contains(&b);
        match from {
            None if ok => from = Some(i),
            Some(a) if !ok => { take(&d[a..i]); from = None; }
            _ => {}
        }
    }
    if let Some(a) = from { take(&d[a..]); }
    out.push(n as f32);
    out.push(if n > 0 { (total as f64 / n as f64) as f32 } else { 0. });
    out.push(total as f32);
    let div = total.max(1) as f64;
    out.extend(dist.iter().map(|&c| (c as f64 / div) as f32));
    out.push(entropy(&dist, total) as f32);
    out.extend(found);
}

fn header(pe: &Pe, out: &mut Vec<f32>) {
    const MACHINES: [u16; 36] = [0, 0x14c, 0x162, 0x166, 0x168, 0x169, 0x184, 0x1a2, 0x1a3, 0x1a4, 0x1a6, 0x1a8, 0x1c0, 0x1c2, 0x1c4, 0x1d3, 0x1f0, 0x1f1, 0x200, 0x266,
        0xffff, 0x284, 0x366, 0x466, 0x520, 0xcef, 0xebc, 0x5032, 0x5064, 0x5128, 0x6232, 0x6264, 0x8664, 0x9041, 0xaa64, 0xc0ee];
    const SYSTEMS: [u16; 14] = [0, 1, 2, 3, 5, 7, 8, 9, 10, 11, 12, 13, 14, 16];
    let p = pe.plus;
    let mut f = |v: f64| out.push(v as f32);
    f(pe.f32(4) as f64);
    f(pe.f16(2) as f64);
    f(pe.f32(12) as f64);
    f(pe.f16(16) as f64);
    f(pe.f32(8) as f64);
    f(MACHINES.iter().position(|&m| m == pe.f16(0)).unwrap_or(0) as f64);
    f(SYSTEMS.iter().position(|&m| m == pe.o16(68)).unwrap_or(0) as f64);
    f(pe.o16(44) as f64);
    f(pe.o16(46) as f64);
    f(pe.opt[2] as f64);
    f(pe.opt[3] as f64);
    for at in [40, 42, 48, 50] { f(pe.o16(at) as f64); }
    for at in [4, 60, 56, 8, 12] { f(pe.o32(at) as f64); }
    for i in 0..4 { f(if p { pe.o64(72 + i * 8) as f64 } else { pe.o32(72 + i * 4) as f64 }); }
    f(pe.o32(16) as f64);
    f(pe.o32(20) as f64);
    f(pe.image_base() as f64);
    f(pe.o32(32) as f64);
    f(pe.o32(64) as f64);
    f(pe.o32(if p { 108 } else { 92 }) as f64);
    for i in 0..16 { f((pe.f16(18) >> i & 1) as f64); }
    for i in 5..16 { f((pe.o16(70) >> i & 1) as f64); }
    // The old DOS header. e_res and e_res2 sit in between and aren't used.
    for i in 0..14 { f(crate::pe::u16_at(pe.d, i * 2).unwrap_or(0) as f64); }
    f(crate::pe::u16_at(pe.d, 36).unwrap_or(0) as f64);
    f(crate::pe::u16_at(pe.d, 38).unwrap_or(0) as f64);
    f(crate::pe::u32_at(pe.d, 60).unwrap_or(0) as f64);
}

const FLAGS: &[(&str, u32)] = &[("TYPE_DSECT", 1), ("TYPE_NOLOAD", 2), ("TYPE_GROUP", 4), ("TYPE_NO_PAD", 8), ("TYPE_COPY", 0x10), ("CNT_CODE", 0x20),
    ("CNT_INITIALIZED_DATA", 0x40), ("CNT_UNINITIALIZED_DATA", 0x80), ("LNK_OTHER", 0x100), ("LNK_INFO", 0x200), ("LNK_OVER", 0x400), ("LNK_REMOVE", 0x800),
    ("LNK_COMDAT", 0x1000), ("MEM_PROTECTED", 0x4000), ("NO_DEFER_SPEC_EXC", 0x4000), ("GPREL", 0x8000), ("MEM_FARDATA", 0x8000), ("MEM_SYSHEAP", 0x10000),
    ("MEM_PURGEABLE", 0x20000), ("MEM_16BIT", 0x20000), ("MEM_LOCKED", 0x40000), ("MEM_PRELOAD", 0x80000), ("ALIGN_1BYTES", 0x100000), ("ALIGN_2BYTES", 0x200000),
    ("ALIGN_4BYTES", 0x300000), ("ALIGN_8BYTES", 0x400000), ("ALIGN_16BYTES", 0x500000), ("ALIGN_32BYTES", 0x600000), ("ALIGN_64BYTES", 0x700000),
    ("ALIGN_128BYTES", 0x800000), ("ALIGN_256BYTES", 0x900000), ("ALIGN_512BYTES", 0xa00000), ("ALIGN_1024BYTES", 0xb00000), ("ALIGN_2048BYTES", 0xc00000),
    ("ALIGN_4096BYTES", 0xd00000), ("ALIGN_8192BYTES", 0xe00000), ("ALIGN_MASK", 0xf00000), ("LNK_NRELOC_OVFL", 0x1000000), ("MEM_DISCARDABLE", 0x2000000),
    ("MEM_NOT_CACHED", 0x4000000), ("MEM_NOT_PAGED", 0x8000000), ("MEM_SHARED", 0x10000000), ("MEM_EXECUTE", 0x20000000), ("MEM_READ", 0x40000000), ("MEM_WRITE", 0x80000000)];

/// bytes.decode(errors="ignore")
fn decoded(b: &[u8]) -> String { b.utf8_chunks().map(|c| c.valid()).collect() }
fn section_name(n: &[u8; 8]) -> String {
    let a = n.iter().position(|&c| c != 0).unwrap_or(8);
    let b = n.iter().rposition(|&c| c != 0).map_or(a, |x| x + 1);
    decoded(&n[a..b]).to_lowercase()
}

fn sections(pe: &Pe, out: &mut Vec<f32>) {
    let len = pe.d.len() as f64;
    let names: Vec<String> = pe.sections.iter().map(|s| section_name(&s.name)).collect();
    let mut entry = pe.section_with(pe.o32(16) as u64).map(|i| names[i].clone()).unwrap_or_default();
    for (s, n) in pe.sections.iter().zip(&names) {
        if !entry.is_empty() { break; }
        if s.flags & 0x2000_0000 != 0 { entry = n.clone(); }
    }
    let over = pe.overlay();
    let (over_size, over_entropy) = over.map_or((0., 0.), |o| (o.len() as f64, entropy_of(o)));
    let mut entropies: Vec<f64> = vec![];
    let mut ratios: Vec<f64> = vec![];
    let mut vratios: Vec<f64> = vec![];
    let (mut sizes, mut vsizes, mut ent, mut props) = (Hasher::new(50, true), Hasher::new(50, true), Hasher::new(50, true), Hasher::new(50, true));
    for (s, n) in pe.sections.iter().zip(&names) {
        let e = entropy_of(pe.whole_section(s));
        entropies.push(e);
        ratios.push(s.raw_size as f64 / len);
        vratios.push(s.raw_size as f64 / s.vsize.max(1) as f64);
        sizes.add(n.as_bytes(), s.raw_size as f64);
        vsizes.add(n.as_bytes(), s.vsize as f64);
        ent.add(n.as_bytes(), e);
        for (f, bit) in FLAGS { if s.flags & bit != 0 { props.add(format!("{n}:{f}").as_bytes(), 1.); } }
    }
    entropies.extend([over_entropy, 0.]);
    ratios.extend([over_size / len, 0.]);
    vratios.push(0.);
    let has = |bits: u32| pe.sections.iter().filter(|s| s.flags & bits == bits).count() as f32;
    out.push(names.len() as f32);
    out.push(pe.sections.iter().filter(|s| s.raw_size == 0).count() as f32);
    out.push(names.iter().filter(|n| n.is_empty()).count() as f32);
    out.push(has(0x6000_0000));
    out.push(has(0x8000_0000));
    for v in [&entropies, &ratios, &vratios] {
        out.push(v.iter().copied().fold(f64::MIN, f64::max) as f32);
        out.push(v.iter().copied().fold(f64::MAX, f64::min) as f32);
    }
    for h in [sizes, vsizes, ent, props] { h.to(out); }
    let mut e = Hasher::new(10, true);
    e.add(entry.as_bytes(), 1.);
    e.to(out);
    out.extend([over_size as f32, (over_size / len) as f32, over_entropy as f32]);
}

fn imports(pe: &Pe, out: &mut Vec<f32>) {
    let (mut libs, mut all) = (Hasher::new(256, false), Hasher::new(1024, false));
    let mut seen = HashSet::new();
    let mut n = 0;
    // In the original, a library that is listed twice keeps only its last list.
    for (i, lib) in pe.imports.iter().enumerate() {
        if pe.imports[i + 1..].iter().any(|l| l.dll == lib.dll) { continue; }
        let low = String::from_utf8_lossy(&lib.dll).to_lowercase();
        if seen.insert(low.clone()) { libs.add(low.as_bytes(), 1.); }
        for f in &lib.names {
            n += 1;
            let mut key = low.clone().into_bytes();
            key.push(b':');
            match f {
                Name::Text(t) => key.extend(&t[..t.len().min(10000)]),
                Name::Ordinal(o) => key.extend(format!("{}:ordinal{o}", String::from_utf8_lossy(&lib.dll)).bytes()),
            }
            all.add(&key, 1.);
        }
    }
    out.push(n as f32);
    out.push(seen.len() as f32);
    libs.to(out);
    all.to(out);
}

fn exports(pe: &Pe, out: &mut Vec<f32>) {
    out.push(if pe.exports.is_empty() { 0. } else { 128. }); // the original counts its own table here, always 128
    let mut h = Hasher::new(128, true);
    for e in &pe.exports {
        match e { Name::Text(t) => h.add(t, 1.), Name::Ordinal(o) => h.add(format!("ordinal{o}").as_bytes(), 1.) }
    }
    h.to(out);
}

/// All numbers for a file. The second value is false when it isn't a Windows program.
pub fn of(d: &[u8]) -> (Vec<f32>, bool) {
    let mut out = Vec::with_capacity(DIM);
    let c = counts(d);
    let pe = Pe::parse(d, &c).ok();
    out.push(d.len() as f32);
    out.push(entropy(&c, d.len() as u64) as f32);
    out.push(pe.is_some() as u8 as f32);
    for i in 0..4 { out.push(d.get(i).copied().unwrap_or(0) as f32); }
    let sum = d.len() as f32;
    out.extend(c.iter().map(|&x| x as f32 / sum));
    byte_entropy(d, &mut out);
    strings(d, &mut out);
    if let Some(pe) = &pe {
        header(pe, &mut out);
        sections(pe, &mut out);
        imports(pe, &mut out);
        exports(pe, &mut out);
        let mut dirs = [0f32; 34];
        for (i, (va, size)) in pe.dirs.iter().enumerate().take(pe.dirs.len().saturating_sub(1)) {
            dirs[2 * i] = *size as f32;
            dirs[2 * i + 1] = *va as f32;
        }
        dirs[32] = pe.has_relocs as u8 as f32;
        dirs[33] = pe.has_dynamic_relocs as u8 as f32;
        out.extend(dirs);
        out.push((pe.rich.len() / 2) as f32);
        let mut h = Hasher::new(32, true);
        for p in pe.rich.chunks_exact(2) { h.add(p[0].to_string().as_bytes(), p[1] as f64); }
        h.to(&mut out);
        out.extend(sign::numbers(d, pe));
        let mut warn = [0f32; 88];
        for &i in pe.warnings.borrow().iter() { warn[i] = 1.; warn[87] += 1.; }
        out.extend(warn);
    }
    out.resize(DIM, 0.);
    (out, pe.is_some())
}

/// Builds the tables ahead of the first file.
pub fn warm() { words(); }
