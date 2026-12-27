#!/usr/bin/env bash
# Read-only check: does this machine have room for a heavy build, test run or
# simulator? Prints what it measured and exits 1 when any limit is crossed or a
# measurement fails. Usage: check-headroom.sh [build folder, default $HOME]
set -euo pipefail
trap 'echo "NOT READY: a measurement failed"' ERR

min_disk_gib=${MIN_DISK_GIB:-25}
min_memory_percent=${MIN_MEMORY_PERCENT:-20}
problems=()

disk_gib=$(df -Pk "${1:-$HOME}" | awk 'NR == 2 { print int($4 / 1048576) }')
read -r load _ < <(uptime | sed -E 's/.*load averages?: *//; s/,//g')

if [ "$(uname)" = Darwin ]; then
  cores=$(sysctl -n hw.ncpu)
  memory_percent=$(memory_pressure -Q | awk '/free percentage/ { print int($NF) }')
  power=$(pmset -g batt)
  if [[ $power == *"'Battery Power'"* ]]; then
    problems+=("on battery: this Mac can sleep during the job")
  fi
  simulators=$(ps -Ao command= | awk '/^launchd_sim / { n++ } END { print n + 0 }')
else
  cores=$(nproc)
  memory_percent=$(awk '/^MemTotal/ { t = $2 } /^MemAvailable/ { a = $2 } END { print int(a * 100 / t) }' /proc/meminfo)
  simulators=0
fi
builds=$(ps -Ao comm= | awk '/(^|\/)xcodebuild$/ { n++ } END { print n + 0 }')

printf 'disk free: %s GiB\nmemory available: %s%%\nload: %s on %s cores\nxcodebuild running: %s\nsimulators booted: %s\n' \
  "$disk_gib" "$memory_percent" "$load" "$cores" "$builds" "$simulators"

[ "$disk_gib" -ge "$min_disk_gib" ] || problems+=("less than $min_disk_gib GiB of disk free")
[ "$memory_percent" -ge "$min_memory_percent" ] || problems+=("less than $min_memory_percent% of memory available")
[ "$builds" -eq 0 ] || problems+=("another xcodebuild is running")
if awk -v l="$load" -v c="$cores" 'BEGIN { exit !(l > c) }'; then
  problems+=("load is above the core count")
fi

[ "${#problems[@]}" -eq 0 ] || { printf 'NOT READY: %s\n' "${problems[@]}"; exit 1; }
echo READY
