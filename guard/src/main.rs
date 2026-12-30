//! bmc-guard: the bmcOS firewall and defender. docs/guard.md explains it.
mod features;
mod fire;
mod jail;
mod judge;
mod list;
mod model;
mod pe;
mod serve;
mod sign;
mod sys;
mod watch;

use std::path::Path;

fn main() {
    let a: Vec<String> = std::env::args().collect();
    let words: Vec<&str> = a.iter().skip(1).map(|s| s.as_str()).collect();
    let r = match words.as_slice() {
        ["serve"] => serve::serve(),
        ["judge", list, model] => judge::serve(Path::new(list), Path::new(model)),
        ["check", file] => std::process::exit(serve::check(file)),
        ["ask", q] => serve::ask(q),
        ["list", out, from @ ..] => (|| {
            let mut b = list::Builder::default();
            for f in from { b.database(Path::new(f))?; }
            println!("{} fingerprints", b.write(Path::new(out))?);
            Ok(())
        })(),
        // For tests/fire.sh, and to make the rules that are there before the service.
        ["rules", w @ ..] => {
            let has = |k: &str| w.iter().any(|x| *x == k);
            let home: Vec<&str> = w.iter().filter_map(|x| x.strip_prefix("home=")).collect();
            let ports: Vec<fire::Port> = w.iter().filter_map(|x| Some(fire::Port { port: x.strip_prefix("tcp=")?.parse().ok()?, udp: false, name: String::new() })).collect();
            print!("{}", fire::rules(!has("off"), has("strict"), has("ssh"), &home, &ports));
            Ok(())
        }
        // For tests/compare.py: the numbers the model sees.
        ["numbers", files @ ..] => files.iter().try_for_each(|f| {
            println!("{}", features::of(&std::fs::read(f)?).0.iter().map(|x| format!("{x:e}")).collect::<Vec<_>>().join(" "));
            Ok(())
        }),
        // For picking the limits: what the checker says about each file.
        ["scores", list, model, files @ ..] => {
            let j = judge::Judge::load(Path::new(list), Path::new(model));
            files.iter().try_for_each(|f| {
                let v = j.file(&std::fs::File::open(f)?, true)?;
                println!("{:.6} {} {} {f}", v.score, v.word, v.what);
                Ok(())
            })
        }
        _ => { eprintln!("bmc-guard check FILE"); std::process::exit(2) }
    };
    if let Err(e) = r { eprintln!("bmc-guard: {e}"); std::process::exit(1); }
}
