#!/bin/zsh -f
tmp=$(mktemp -d) || exit 1
export HOME="$tmp"
trap 'rm -rf -- "$tmp"' EXIT
source "$1"
set -eu
mkdir -p "$logDir"
cd "$logDir"
touch wake-check-2026-01-01.log wake-check-2026-01-02.log unrelated.log
ln -s unrelated.log wake-check-2026-01-03.log
touch -t 202601010000 wake-check-2026-01-01.log unrelated.log
touch -t 202601010001 wake-check-2026-01-02.log
prune_logs "$(strftime -r '%Y%m%d%H%M%S' 20260108000000)"
[[ ! -e wake-check-2026-01-01.log && -f wake-check-2026-01-02.log ]]
[[ -f unrelated.log && -L wake-check-2026-01-03.log ]]

sysctl() { print 'swap usage' }
ifconfig() { print 'en1: flags\n  inet 192.0.2.1\n  status: active' }
ps() {
  [[ "$*" == '-A -o pcpu=,rss=,pid=,ucomm=' ]] || return 1
  print '9.0 900 1 zed\n0.1 200 2 corespotlightd'
}
monitor <<'FRAMES' || [[ $? == 1 ]]
1767225600 start
pressure=normal
swap interval=? in=? out=?

1767225603 burst
pressure=warn
swap interval=3.000s in=1.00MiB out=0.00MiB
app=Editor.app sum=100/0/0/? 1=100/0/0/?

FRAMES
log=$(strftime 'wake-check-%Y-%m-%d.log' 1767225600)
grep -q 'pressure=warn' "$log"
grep -q 'app=Editor.app sum=100/0/0/?' "$log"
grep -q 'swap interval=3.000s in=1.00MiB out=0.00MiB' "$log"
grep -q 'en1 link=active IPv4=yes' "$log"
! grep -q '192.0.2.1' "$log" || exit 1
[[ $(grep -c corespotlightd "$log") == 2 ]]

# Exercise a multi-read sample and discard the incomplete one at EOF.
large=${(l:40000::x:):-}
monitor <<FRAMES || [[ $? == 1 ]]
1767225606 burst
app=$large

1767225609 burst
incomplete
FRAMES
[[ $(grep "^app=x" "$log") == "app=$large" ]]
! grep -q incomplete "$log" || exit 1
