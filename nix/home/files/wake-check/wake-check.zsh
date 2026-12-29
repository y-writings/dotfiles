#!/bin/zsh -f
# The LaunchAgent supplies a live stream of macOS wake events on stdin.
emulate -R zsh
export LC_ALL=C
umask 077
zmodload zsh/datetime || exit 1
zmodload zsh/zselect || exit 1
zmodload zsh/stat || exit 1

typeset -i previousIn=-1 previousOut=-1 previousTime=0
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

sample_memory() {
  local -a counts
  counts=($(vm_stat | awk '
    NR==1 {size=$8}
    /^Swapins:/ {si=$2+0}
    /^Swapouts:/ {so=$2+0}
    /^Pages occupied by compressor:/ {c=$NF+0}
    END {if(size>0 && si!="" && so!="" && c!="") printf "%.0f %.0f %.0f %.0f\n",size,si,so,c}'))
  if (( ${#counts} == 4 )); then
    if (( previousIn >= 0 )); then
      printf 'swap interval=%ds in=%.2fMiB out=%.2fMiB\n' \
        $(( $1-previousTime )) \
        $(( (counts[2]-previousIn)*counts[1]/1048576.0 )) \
        $(( (counts[3]-previousOut)*counts[1]/1048576.0 ))
    fi
    previousTime=$1
    previousIn=$counts[2]
    previousOut=$counts[3]
    print "compressor (MiB) $(( counts[4]*counts[1]/1048576 ))"
  else
    print 'vm_stat unavailable'
  fi
  sysctl -n vm.swapusage 2>/dev/null || print 'swap usage unavailable'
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
  } | awk '!seen[$3]++'
}

sample() {
  local now=$1 reason=$2
  local file="$logDir/$(strftime 'wake-check-%Y-%m-%d.log' "$now")"
  [[ ! -L $file && ( ! -e $file || -f $file ) ]] || return 1
  {
    strftime "%Y-%m-%d %H:%M:%S %Z $reason" "$now"
    sample_memory "$now"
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
  } >> "$file" 2>&1
}

# Wait on the event pipe, including during the five-minute idle interval.
# A closed pipe exits the job so launchd can restart both processes.
monitor() {
  local reason=start event
  local -F deadline=$(( EPOCHREALTIME+300 )) next
  local -i cleanup=0 delay
  while true; do
    if (( EPOCHSECONDS >= cleanup )); then
      prune_logs "$EPOCHSECONDS"
      cleanup=$(( EPOCHSECONDS+300 ))
    fi
    next=$(( EPOCHREALTIME + (EPOCHREALTIME < deadline ? 3 : 300) ))
    sample "$EPOCHSECONDS" "$reason" || return 1
    delay=$(( (next-EPOCHREALTIME)*100 ))
    (( delay < 1 )) && delay=1
    if zselect -t "$delay" 0; then
      read -r event || return 1
      [[ $event == wake ]] || return 1
      deadline=$(( EPOCHREALTIME+300 ))
      reason=wake
    elif (( EPOCHREALTIME < deadline )); then
      reason=burst
    else
      reason=periodic
    fi
  done
}

if [[ $ZSH_EVAL_CONTEXT == toplevel ]]; then
  export PATH=/usr/bin:/bin:/usr/sbin:/sbin
  [[ -n $HOME && -x $1 && ! -L $logDir ]] || exit 1
  mkdir -p "$logDir" || exit 1
  "$1" | monitor
fi
