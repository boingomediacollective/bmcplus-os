# Parts

Each folder here is one piece of the system that can be built and joined on its own.

| File | What it does |
| --- | --- |
| `packages.txt` | Ubuntu packages to add, one on each line |
| `files/` | Copied over the system as it is |
| `setup.sh` | Runs as root inside the system while the image is made, before `image/setup.sh`. There is no `founder` user yet |

Start-up services go in `files/etc/systemd/system/`; turn them on from `setup.sh` with `systemctl enable`.
