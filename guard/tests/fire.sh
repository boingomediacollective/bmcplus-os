#!/bin/sh
# Two pretend laptops on one cable, one behind the bmcOS firewall. Usage: fire.sh BMC_GUARD (as root)
set -e
G=$1; A=bmca$$; B=bmcb$$
trap 'ip netns pids $B | xargs -r kill; ip netns pids $A | xargs -r kill; ip netns del $A; ip netns del $B' EXIT
ip netns add $A; ip netns add $B
ip link add eth0 netns $A type veth peer name eth0 netns $B
for n in $A:1 $B:2; do ip -n ${n%:*} addr add 10.9.9.${n#*:}/24 dev eth0; ip -n ${n%:*} link set eth0 up; ip -n ${n%:*} link set lo up; done
serve() { ip netns exec "$1" python3 -c "
import socketserver,sys
class H(socketserver.BaseRequestHandler):
    def handle(s): s.request.sendall(b'hi')
socketserver.ThreadingTCPServer.allow_reuse_address=True
socketserver.ThreadingTCPServer(('',int(sys.argv[1])),H).serve_forever()" "$2" & }
for p in 53317 53318 8080 25565; do serve $B $p; done; serve $A 9000; sleep 1
hit() { ip netns exec "$1" timeout 1 python3 -c "import socket,sys; s=socket.create_connection((sys.argv[1],int(sys.argv[2])),.7); sys.exit(s.recv(9)!=b'hi')" "$2" "$3" 2>/dev/null; }
want() { if hit $A 10.9.9.2 $1; then r=in; else r=out; fi; [ $r = $2 ] && echo "ok     $3: port $1 is $r" || { echo "FAILED $3: port $1 is $r"; bad=1; }; }
rules() { "$G" rules "$@" | ip netns exec $B nft -f -; }
want 8080 in "no firewall"
ip netns exec $B nft -f "$(dirname "$0")/../../image/parts/guard/files/usr/lib/bmcplus/firewall.nft"
for p in 53317 8080; do want $p out "before the service starts"; done
rules on; for p in 53317 8080 25565; do want $p out "away"; done
hit $B 10.9.9.1 9000 && echo "ok     connections from the laptop work" || { echo FAILED outgoing; bad=1; }
hit $B 127.0.0.1 8080 && echo "ok     its own programs can talk to each other" || { echo FAILED loopback; bad=1; }
rules on home=eth0; want 53317 in home; want 53318 in home; want 8080 out home
rules on home=eth0 tcp=25565; want 25565 in "opened port"
rules strict home=eth0 tcp=25565; for p in 53317 53318 25565; do want $p out strict; done
n=$(ip netns exec $B nft -j list counter inet bmcos blocked | python3 -c 'import json,sys; print([x["counter"]["packets"] for x in json.load(sys.stdin)["nftables"] if "counter" in x][0])')
[ "$n" -ge 2 ] && echo "ok     $n visits counted" || { echo "FAILED counter $n"; bad=1; }
rules off; want 8080 in "turned off"
exit ${bad:-0}
