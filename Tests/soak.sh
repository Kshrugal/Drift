#!/bin/bash
# Subsample process counters only. No listening history or memory contents are collected.
set -eu
cd "$(dirname "$0")/.."
duration=${1:-1800}
interval=${2:-60}
[[ "$duration" =~ ^[0-9]+$ && "$interval" =~ ^[0-9]+$ ]] && (( interval > 0 )) || exit 2
exe="$PWD/Drift.app/Contents/MacOS/Drift"
pid="$(ps -axo pid=,command= | awk -v exe="$exe" '{p=$1; sub(/^[ \t]*[0-9]+[ \t]+/,"");if ($0==exe) print p}')"
[[ "$pid" =~ ^[0-9]+$ ]] || { echo 'Expected one running release instance' >&2; exit 1; }
identity="$(ps -p "$pid" -o lstart=)"
printf 'seconds,main_cpu_time,main_rss_kib,main_footprint\n'
start=$SECONDS
while [[ "$(ps -p "$pid" -o lstart=)" == "$identity" ]]; do
  stats="$(ps -p "$pid" -o time=,rss= | awk '{print $1 "," $2}')"
  size="$(vmmap -summary "$pid" | awk '/Physical footprint:/{print $3;exit}')"
  [[ -n "$size" ]] || exit 1
  elapsed=$((SECONDS-start))
  printf '%d,%s,%s\n' "$elapsed" "$stats" "$size"
  (( elapsed < duration )) || exit 0
  if (( duration - elapsed < interval )); then sleep $((duration-elapsed)); else sleep "$interval"; fi
done
echo 'Release instance changed during the run' >&2
exit 1
