# A program that misses a library only fails once someone uses it, so look now.
for f in /usr/bin/bmc-shell /usr/lib/bmcplus/bmc-apps /usr/lib/bmcplus/bmc-lockd; do
	[ -e "$f" ] || { echo "$f is not there"; exit 1; }
	missing=$(ldd "$f" | grep 'not found') || continue
	echo "$f misses: $missing"; exit 1
done
