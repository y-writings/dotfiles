#!/bin/zsh -f
# The LaunchAgent supplies framed native samples on stdin.
emulate -R zsh
export LC_ALL=C
umask 077
zmodload zsh/datetime || exit 1
zmodload zsh/stat || exit 1

typeset -r logDir="$HOME/Library/Logs/wake-check"

prune_logs() {
  local file
  local -a modified
  for file in "$logDir"/wake-check-????-??-??.log(N.); do
    [[ ${file:t} == wake-check-<0000-9999>-<01-12>-<01-31>.log ]] || continue
    zstat -A modified +mtime "$file" || continue
    if (( $1 - modified[1] >= 7*86400 )); then
      rm -f -- "$file"
    fi
  done
}

sample_processes() {
  local processes
  # ucomm excludes command-line arguments. Keep the PID to distinguish helpers.
  processes=$(ps -A -o pcpu=,rss=,pid=,ucomm= 2>/dev/null) || {
    print 'ps unavailable'
    return
  }
  print 'CPU%  RSS(KiB)  PID  name'
  {
    print -r -- "$processes" | sort -k1,1nr | head -n 8
    print -r -- "$processes" | sort -k2,2nr | head -n 6
    print -r -- "$processes" | grep -Ei 'spotlight|mds|mdworker|intelligence|inference|siri|modelmanager|WindowServer|kernel_task|airportd'
  } | awk '$1 ~ /^[0-9.]+$/ && $2 ~ /^[0-9]+$/ && $3 ~ /^[0-9]+$/ && !/\// && !seen[$3]++'
}

sample() {
  local now=$1 reason=$2
  local file="$logDir/$(strftime 'wake-check-%Y-%m-%d.log' "$now")"
  [[ ! -L $file && ( ! -e $file || -f $file ) ]] || return 1
  {
    strftime "%Y-%m-%d %H:%M:%S %Z $reason" "$now"
    local line
    while true; do
      IFS= read -r line || return 1
      [[ -n $line ]] || break
      print -r -- "$line"
    done
    sysctl -n vm.swapusage 2>/dev/null || print 'swap usage unavailable'
    # Wi-Fi isn't always en0. Record link and IPv4 availability, never addresses.
    ifconfig -a 2>/dev/null | awk '
      function report() {if (dev ~ /^en[0-9]+$/)
        print dev, "link=" (link?link:"unknown"), "IPv4=" (ip?"yes":"no")}
      /^[^[:space:]]/ {report(); dev=$1; sub(/:$/, "", dev); link=""; ip=0}
      $1=="status:" {link=$2}
      $1=="inet" && $2 !~ /^169[.]254[.]/ {ip=1}
      END {report()}'
    sample_processes
    print
  } >> "$file" 2>/dev/null
}

# EOF restarts the whole job through launchd.
monitor() {
  local now reason
  local -i cleanup=0
  while read -r now reason; do
    if (( now >= cleanup )); then
      prune_logs "$now"
      cleanup=$(( now+300 ))
    fi
    sample "$now" "$reason" || return 1
  done
  return 1
}

if [[ $ZSH_EVAL_CONTEXT == toplevel ]]; then
  export PATH=/usr/bin:/bin:/usr/sbin:/sbin
  [[ -n $HOME && -x $1 && ! -L $logDir ]] || exit 1
  mkdir -p "$logDir" || exit 1
  "$1" | monitor
fi
