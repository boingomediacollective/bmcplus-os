//! The firewall: nothing gets in unless this laptop asked for it. The rules are the kernel's own (nftables).

use serde_json::{json, Value};
use std::io::{self, Write};
use std::process::{Command, Stdio};

#[derive(Clone, Debug, PartialEq)]
pub struct Net { pub id: String, pub device: String, pub wifi: bool, pub name: String, pub open: bool }

#[derive(Clone, Debug, PartialEq)]
pub struct Port { pub port: u16, pub udp: bool, pub name: String }

/// Names of network devices go into the rules, so only plain ones count.
fn plain(d: &str) -> bool { !d.is_empty() && d.len() < 16 && d.bytes().all(|b| b.is_ascii_alphanumeric() || b"-_.".contains(&b)) }

pub fn rules(on: bool, strict: bool, ssh: bool, home: &[&str], ports: &[Port]) -> String {
    let mut r = String::from("table inet bmcos {}\ndelete table inet bmcos\n");
    if !on { return r; }
    r += "table inet bmcos {\n counter blocked {}\n chain in {\n  type filter hook input priority filter; policy drop;\n";
    r += "  iif lo accept\n  ct state established,related accept\n  ct state invalid drop\n";
    // What a network needs to work at all: its address, and finding the router.
    r += "  icmpv6 type { nd-neighbor-solicit, nd-neighbor-advert, nd-router-advert, nd-redirect, mld-listener-query } ip6 hoplimit { 1, 255 } accept\n";
    r += "  meta nfproto ipv4 udp sport 67 udp dport 68 accept\n  ip6 saddr fe80::/10 udp sport 547 udp dport 546 accept\n";
    if !strict {
        let home: Vec<String> = home.iter().filter(|d| plain(d)).map(|d| format!("\"{d}\"")).collect();
        if !home.is_empty() {
            let i = format!("  iifname {{ {} }}", home.join(", "));
            r += &format!("{i} udp dport {{ 5353, 53317 }} accept\n{i} tcp dport {{ 53317, 53318 }} accept\n{i} icmp type echo-request accept\n{i} icmpv6 type echo-request accept\n");
            if ssh { r += &format!("{i} tcp dport 22 accept\n"); }
        }
        for p in ports { r += &format!("  {} dport {} accept\n", if p.udp { "udp" } else { "tcp" }, p.port); }
    }
    r += "  meta pkttype != host drop\n  counter name blocked drop\n }\n chain through {\n  type filter hook forward priority filter; policy drop;\n  ct state established,related accept\n }\n}\n";
    r
}

pub fn load(rules: &str) -> io::Result<()> {
    let mut c = Command::new("/usr/sbin/nft").args(["-f", "-"]).stdin(Stdio::piped()).stdout(Stdio::null()).stderr(Stdio::piped()).spawn()?;
    c.stdin.take().unwrap().write_all(rules.as_bytes())?;
    let o = c.wait_with_output()?;
    if o.status.success() { Ok(()) } else { Err(io::Error::other(String::from_utf8_lossy(&o.stderr).into_owned())) }
}

/// Unasked visitors turned away since the rules were loaded.
pub fn blocked() -> Option<u64> {
    let o = Command::new("/usr/sbin/nft").args(["-j", "list", "counter", "inet", "bmcos", "blocked"]).stderr(Stdio::null()).output().ok()?;
    let v: Value = serde_json::from_slice(&o.stdout).ok()?;
    v["nftables"].as_array()?.iter().find_map(|x| x["counter"]["packets"].as_u64())
}

/// One line of "nmcli -t": colons inside a value have a backslash in front.
fn split(l: &str) -> Vec<String> {
    let mut out = vec![String::new()];
    let mut c = l.chars();
    while let Some(x) = c.next() {
        match x { '\\' => out.last_mut().unwrap().extend(c.next()), ':' => out.push(String::new()), x => out.last_mut().unwrap().push(x) }
    }
    out
}

pub fn networks() -> Vec<Net> {
    let run = |a: &[&str]| Command::new("/usr/bin/nmcli").args(a).env("LC_ALL", "C").stderr(Stdio::null()).output().map(|o| String::from_utf8_lossy(&o.stdout).into_owned()).unwrap_or_default();
    parse(&run(&["-t", "-f", "UUID,DEVICE,TYPE,NAME", "connection", "show", "--active"]), |id| {
        run(&["-g", "802-11-wireless-security.key-mgmt", "connection", "show", "uuid", id]).trim().is_empty()
    })
}
fn parse(text: &str, open: impl Fn(&str) -> bool) -> Vec<Net> {
    text.lines().map(split).filter(|f| f.len() == 4 && plain(&f[1]) && (f[2] == "802-11-wireless" || f[2] == "802-3-ethernet"))
        .map(|f| { let wifi = f[2] == "802-11-wireless"; Net { open: wifi && open(&f[0]), wifi, id: f[0].clone(), device: f[1].clone(), name: f[3].clone() } }).collect()
}

pub fn port_from(v: &Value) -> Option<Port> {
    let port = v["port"].as_u64().filter(|p| (1..=65535).contains(p))? as u16;
    Some(Port { port, udp: v["udp"].as_bool()?, name: v["name"].as_str()?.chars().filter(|c| !c.is_control()).take(40).collect() })
}
pub fn port_to(p: &Port) -> Value { json!({"port": p.port, "udp": p.udp, "name": p.name}) }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn reads_network_names() {
        let n = parse("u-1:wlp1s0:802-11-wireless:Caf\\:e \\\\o\nu-2:lo:loopback:lo\nu-3:x y:802-3-ethernet:bad\nu-4:eth0:802-3-ethernet:Wired\n", |i| i == "u-1");
        assert_eq!(n.len(), 2);
        assert_eq!((n[0].name.as_str(), n[0].open, n[1].wifi), ("Caf:e \\o", true, false));
    }
    #[test]
    fn strict_lets_nothing_in() {
        let p = [Port { port: 25565, udp: false, name: "Game".into() }];
        assert!(rules(true, false, false, &["wlan0", "a\"; drop"], &p).contains("tcp dport 25565 accept"));
        assert!(!rules(true, false, true, &["a\"; drop"], &p).contains("5353"));
        let s = rules(true, true, true, &["wlan0"], &p);
        assert!(!s.contains("25565") && !s.contains("53317") && !s.contains("53318") && s.contains("policy drop"));
        assert!(!rules(false, false, false, &[], &[]).contains("policy"));
        assert!(rules(true, false, true, &["wlan0"], &[]).contains("tcp dport 22 ") && !rules(true, false, true, &[], &[]).contains("dport 22 ") && !rules(true, false, false, &["wlan0"], &[]).contains("dport 22 "));
    }
}
