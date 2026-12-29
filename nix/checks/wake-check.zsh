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

vm_stat() {
  print 'Mach Virtual Memory Statistics: (page size of 16384 bytes)'
  print 'Pages occupied by compressor: 128.'
  print "Swapins: $reads."
  print 'Swapouts: 0.'
}
sysctl() { print 'swap usage' }
ifconfig() { print 'en1: flags\n  inet 192.0.2.1\n  status: active' }
ps() {
  [[ "$*" == '-A -o pcpu=,rss=,pid=,ucomm=' ]] || return 1
  print '9.0 900 1 zed\n0.1 200 2 corespotlightd'
}
reads=0
sample 1767225600 start
reads=64
sample 1767225603 burst
log=$(strftime 'wake-check-%Y-%m-%d.log' 1767225600)
grep -q 'swap interval=3s in=1.00MiB out=0.00MiB' "$log"
grep -q 'en1 link=active IPv4=yes' "$log"
! grep -q '192.0.2.1' "$log" || exit 1
[[ $(grep -c corespotlightd "$log") == 2 ]]

# Simulate two complete bursts and a wake while waiting for a periodic sample.
test_schedule() {
  local -hF EPOCHREALTIME=1000
  local -hi EPOCHSECONDS=1000
  local -i step=0
  local -a samples
  sample() { samples+=("$1 $2") }
  zselect() {
    (( ++step ))
    if (( step == 102 || step >= 203 )); then
      (( EPOCHREALTIME += 5 ))
      EPOCHSECONDS=$EPOCHREALTIME
      return 0
    fi
    (( EPOCHREALTIME += $2/100.0 ))
    EPOCHSECONDS=$EPOCHREALTIME
    return 1
  }
  monitor <<< wake || true
  [[ $step == 203 && ${samples[1]} == '1000 start' ]]
  [[ ${samples[100]} == '1297 burst' && ${samples[101]} == '1300 periodic' ]]
  [[ ${samples[102]} == '1600 periodic' && ${samples[103]} == '1605 wake' ]]
  [[ ${samples[202]} == '1902 burst' && ${samples[203]} == '1905 periodic' ]]
}
test_schedule
