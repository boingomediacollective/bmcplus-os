//! What a Windows program's signature looks like. It feeds the model eight numbers and proves nothing by itself:
//! nobody checks here that the signature is genuine, so a signed file never gets a free pass.

use crate::pe::{u16_at, u32_at, Pe};

/// One DER value: its tag, what is inside, and what follows it.
fn der(d: &[u8]) -> Option<(u8, &[u8], &[u8])> {
    let (&tag, &first) = (d.first()?, d.get(1)?);
    let (len, at) = if first < 0x80 {
        (first as usize, 2)
    } else {
        let n = (first & 0x7f) as usize;
        if n == 0 || n > 4 { return None; }
        (d.get(2..2 + n)?.iter().fold(0usize, |a, &b| a << 8 | b as usize), 2 + n)
    };
    let end = at.checked_add(len)?;
    Some((tag, d.get(at..end)?, &d[end..]))
}
fn all(mut d: &[u8]) -> Option<Vec<(u8, &[u8])>> {
    let mut out = vec![];
    while !d.is_empty() {
        let (t, v, rest) = der(d)?;
        out.push((t, v));
        d = rest;
    }
    Some(out)
}
const OPUS: &[u8] = &[0x2b, 6, 1, 4, 1, 0x82, 0x37, 2, 1, 12];
const NESTED: &[u8] = &[0x2b, 6, 1, 4, 1, 0x82, 0x37, 2, 4, 1];
const STAMP: &[u8] = &[0x2b, 6, 1, 4, 1, 0x82, 0x37, 3, 3, 1];
const COUNTER: &[u8] = &[0x2a, 0x86, 0x48, 0x86, 0xf7, 13, 1, 9, 6];
const TIME: &[u8] = &[0x2a, 0x86, 0x48, 0x86, 0xf7, 13, 1, 9, 5];

/// The values of one attribute in a list of them.
fn attribute<'a>(list: &'a [u8], id: &[u8]) -> Option<Vec<(u8, &'a [u8])>> {
    all(list)?.into_iter().find_map(|(_, a)| {
        let a = all(a)?;
        (a.first()?.1 == id).then(|| all(a.get(1)?.1)).flatten()
    })
}

struct Signer<'a> { signed: &'a [u8], loose: &'a [u8] }
fn signer(si: &[u8]) -> Option<Signer<'_>> {
    let parts = all(si)?;
    let find = |t| parts.iter().find(|p| p.0 == t).map_or(&[][..], |p| p.1);
    Some(Signer { signed: find(0xa0), loose: find(0xa1) })
}
/// ContentInfo, down to the parts of its SignedData
fn signed_data(d: &[u8]) -> Option<Vec<(u8, &[u8])>> {
    let (_, info, _) = der(d)?;
    parts_of(info)
}
fn parts_of(info: &[u8]) -> Option<Vec<(u8, &[u8])>> {
    let info = all(info)?;
    let (_, data, _) = der(info.get(1)?.1)?;
    all(data)
}

/// Seconds since 1970 from "YYMMDDhhmmssZ" or "YYYYMMDDhhmmss[.f]Z"
fn time(tag: u8, v: &[u8]) -> Option<f64> {
    let digits: Vec<i64> = v.iter().take_while(|c| c.is_ascii_digit()).map(|c| (c - b'0') as i64).collect();
    let two = |i: usize| Some(digits.get(i)? * 10 + digits.get(i + 1)?);
    let (year, at) = if tag == 0x17 { let y = two(0)?; (if y < 50 { 2000 + y } else { 1900 + y }, 2) } else { (two(0)? * 100 + two(2)?, 4) };
    let (m, d, h, min, s) = (two(at)?, two(at + 2)?, two(at + 4)?, two(at + 6)?, two(at + 8).unwrap_or(0));
    let y = if m <= 2 { year - 1 } else { year };
    let era = y.div_euclid(400);
    let doy = (153 * (m + if m > 2 { -3 } else { 9 }) + 2) / 5 + d - 1;
    let yoe = y - era * 400;
    let days = era * 146097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719468;
    // Some stamps carry ".123" too.
    let rest = v.get(digits.len()..).filter(|r| r.first() == Some(&b'.')).map_or(0., |r| {
        r[1..].iter().take_while(|c| c.is_ascii_digit()).fold((0., 0.1), |(n, p), c| (n + (c - b'0') as f64 * p, p / 10.)).0
    });
    Some((days * 86400 + h * 3600 + min * 60 + s) as f64 + rest)
}

fn stamp_time(s: &Signer) -> Option<Option<f64>> {
    if let Some(v) = attribute(s.loose, STAMP) {
        let data = parts_of(v.first()?.1)?;
        let content = all(data.get(2)?.1)?;
        let (_, inner, _) = der(content.get(1)?.1)?;
        let (_, info, _) = der(inner)?;
        let t = all(info)?.into_iter().find(|p| p.0 == 0x18)?;
        return Some(Some(time(t.0, t.1)?));
    }
    if let Some(v) = attribute(s.loose, COUNTER) {
        let c = signer(v.first()?.1)?;
        let t = attribute(c.signed, TIME)?;
        return Some(Some(time(t.first()?.0, t.first()?.1)?));
    }
    Some(None)
}

#[derive(Default)]
struct Seen { certs: f64, own: f64, no_name: f64, no_counter: f64, bad: f64, depth: f64, latest: f64, diff: f64 }

fn look(data: Vec<(u8, &[u8])>, pe: &Pe, n: &mut Seen, level: u32) -> Option<()> {
    let infos = all(data.iter().rev().find(|p| p.0 == 0x31)?.1)?;
    let s = signer(infos.first()?.1)?;
    n.certs += 1.;
    let name = attribute(s.signed, OPUS).and_then(|v| all(v.first()?.1)).map_or(false, |p| p.iter().any(|x| x.0 == 0xa0));
    if !name { n.no_name = 1.; }
    match stamp_time(&s)? {
        Some(t) => {
            n.latest = n.latest.max(t);
            n.diff = t - pe.f32(4) as f64;
        }
        None => n.no_counter = 1.,
    }
    let certs = data.iter().find(|p| p.0 == 0xa0).map_or(Some(vec![]), |p| all(p.1))?;
    let certs: Vec<_> = certs.iter().filter(|c| c.0 == 0x30).collect();
    n.depth = n.depth.max(certs.len() as f64);
    for c in certs.iter().take(certs.len().saturating_sub(1)) {
        let body = all(der(c.1)?.1)?;
        // [0] version, serial, algorithm, issuer, validity, subject
        let k = (body.first()?.0 == 0xa0) as usize;
        if body.get(k + 2)?.1 == body.get(k + 4)?.1 { n.own = 1.; }
    }
    if level < 4 {
        for inner in attribute(s.loose, NESTED).unwrap_or_default() { look(parts_of(inner.1)?, pe, n, level + 1)?; }
    }
    Some(())
}

pub fn numbers(d: &[u8], pe: &Pe) -> [f32; 8] {
    let mut n = Seen::default();
    if let Some(&(at, size)) = pe.dirs.get(4).filter(|x| x.0 != 0 && x.1 != 0) {
        let (mut at, end) = (at as usize, at as usize + size as usize);
        while end <= d.len() && n.bad == 0. && at + 8 <= end {
            let (Some(len), Some(kind)) = (u32_at(d, at), u16_at(d, at + 6)) else { break };
            let len = len as usize;
            if len <= 8 || at + len > end { n.bad = 1.; break; }
            if kind == 2 && signed_data(&d[at + 8..at + len]).and_then(|s| look(s, pe, &mut n, 0)).is_none() { n.bad = 1.; }
            at += (len + 7) & !7;
        }
    }
    [n.certs, n.own, n.no_name, n.no_counter, n.bad, n.depth, n.latest, n.diff].map(|x| x as f32)
}
