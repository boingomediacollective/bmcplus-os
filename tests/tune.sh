#!/bin/bash
# The root helper behind Settings, against a pretend system in a folder.
cd "$(dirname "$0")/.." || exit 1
export ROOT; ROOT=$(mktemp -d); trap 'rm -rf "$ROOT"' EXIT
T=image/parts/settings/files/usr/lib/bmcplus/tune; F=$ROOT/var/lib/bmcplus/settings/tuning; bad=0
mkdir -p "$ROOT"/{proc/sys/vm,sys/kernel/mm/transparent_hugepage,sys/devices/system/cpu/intel_pstate,sys/block/mmcblk0/queue,sys/class/power_supply/BAT0,etc,usr/share/zoneinfo/Europe,run/bmcplus,var/lib/bmcplus/settings}
echo 150 > "$ROOT/proc/sys/vm/swappiness"; echo 'always [madvise] never' > "$ROOT/sys/kernel/mm/transparent_hugepage/enabled"; echo 20 > "$ROOT/sys/devices/system/cpu/intel_pstate/min_perf_pct"
echo '[none] mq-deadline' > "$ROOT/sys/block/mmcblk0/queue/scheduler"; echo 100 > "$ROOT/sys/class/power_supply/BAT0/charge_control_end_threshold"
: > "$ROOT/usr/share/zoneinfo/Europe/Paris"; echo bmcos > "$ROOT/etc/hostname"; printf '127.0.0.1 localhost\n127.0.1.1 bmcos\n' > "$ROOT/etc/hosts"
is() { local v; v=$(cat "$ROOT/$1" 2>/dev/null); [ "$v" = "$2" ] || { echo "$3: wanted \"$2\", found \"$v\""; bad=1; }; }
go() { printf "$1" > "$F"; sh "$T" $2 || { echo "failed: $1"; bad=1; }; }

go 'swap=60\nfloor=40\ncharge=80\ndisk=mq-deadline\npages=always\nzone=Europe/Paris\nhost=edit-1\n'
is proc/sys/vm/swappiness 60 swap; is sys/devices/system/cpu/intel_pstate/min_perf_pct 40 floor; is sys/block/mmcblk0/queue/scheduler mq-deadline disk
is sys/kernel/mm/transparent_hugepage/enabled always pages; is sys/class/power_supply/BAT0/charge_control_end_threshold 80 charge; is etc/hostname edit-1 host; is etc/timezone Europe/Paris zone
[ "$(readlink "$ROOT/etc/localtime")" = /usr/share/zoneinfo/Europe/Paris ] || { echo zone link; bad=1; }
grep -qx '127.0.1.1 edit-1' "$ROOT/etc/hosts" && [ "$(wc -l < "$ROOT/etc/hosts")" = 2 ] || { echo hosts; bad=1; }
go ''
is proc/sys/vm/swappiness 150 "swap back"; is sys/devices/system/cpu/intel_pstate/min_perf_pct 20 "floor back"; is sys/block/mmcblk0/queue/scheduler none "disk back"; is sys/class/power_supply/BAT0/charge_control_end_threshold 100 "charge back"

# Nothing but the exact words counts.
touch "$ROOT/canary"
go "swap=201\nswap=-1\nswap=07\nswap=1 0\nswap=\$(rm $ROOT/canary)\nfloor=4\ncharge=49\ndisk=../../x\ndisk=*\npages=sometimes\nzone=../../../etc/passwd\nzone=/etc/passwd\nzone=Europe/Nowhere\nhost=-a\nhost=a b\nhost=UP\nhost=\`rm $ROOT/canary\`\nPATH=/x\nR=/x\nFILE=/x\n"
is proc/sys/vm/swappiness 150 "bad swap"; is etc/hostname edit-1 "bad host"; is etc/timezone Europe/Paris "bad zone"; is sys/block/mmcblk0/queue/scheduler none "bad disk"; [ -e "$ROOT/canary" ] || { echo "it ran something"; bad=1; }
rm "$F"; echo 'swap=10' > "$ROOT/else"; ln -s "$ROOT/else" "$F"; sh "$T"; is proc/sys/vm/swappiness 150 "a link is not followed"; rm "$F"

# A start that never reached the desktop leaves the risky ones out until they change.
go 'swap=100\ncharge=80\n' boot; is proc/sys/vm/swappiness 100 "first start"; [ -e "$ROOT/var/lib/bmcplus/tune/trying" ] || { echo "no mark"; bad=1; }
sh "$T" boot; is proc/sys/vm/swappiness 150 "after a bad start"; is sys/class/power_supply/BAT0/charge_control_end_threshold 80 "the safe ones stay"; [ -e "$ROOT/run/bmcplus/tuning-skipped" ] || { echo "not told"; bad=1; }
sh "$T" boot; is proc/sys/vm/swappiness 150 "and the start after that"
go 'swap=90\n'; is proc/sys/vm/swappiness 90 "changed"; [ ! -e "$ROOT/run/bmcplus/tuning-skipped" ] || { echo "still told"; bad=1; }
go 'swap=90\n' boot; rm -f "$ROOT/var/lib/bmcplus/tune/trying"; sh "$T" boot; is proc/sys/vm/swappiness 90 "after a good start"
[ $bad = 0 ] && echo "tune: all good"; exit $bad
