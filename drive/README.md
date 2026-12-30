# The shared drive

`core` is the link and the folder's rules, `host` is BMC+ Share for the home PC, `laptop` is `bmc-drive`, which shows `~/Shared` in bmcOS. Why it is built this way, and what it guards against: [the design](../docs/superpowers/specs/2026-12-29-shared-drive-design.md).

    cargo test --features pretend                                          # rules, link, backups
    cargo build --features bmc-drive/pretend,bmc-share/pretend
    python3 -m pytest tests -q                                             # a pretend PC and two laptops (needs FUSE)

`pretend` opens test doors (a pretend network, BMC+ and drives). Nothing that ships is built with it. The "Shared drive" workflow repeats this on real Windows, joins a Windows PC and a laptop over the internet, and builds the Windows program.

The desktop talks to `bmc-drive` over `$XDG_RUNTIME_DIR/bmc-drive`, one JSON object on each line; see `laptop/src/desk.rs`.
