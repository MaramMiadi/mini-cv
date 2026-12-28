#!/usr/bin/env bash
# Capture the actual job transcript in a terminal running on the CI host.
set -euo pipefail
sudo apt-get update -qq
sudo apt-get install -y -qq xterm xvfb xauth imagemagick >/dev/null
mkdir -p reports
export LC_ALL=C.UTF-8
for file in reports/*.log; do
  [[ -s "$file" ]] || continue
  sed -E 's/\x1B\[[0-9;?]*[a-zA-Z]//g' "$file" | cut -c1-118 | tail -32 >"$file.screen"
  xvfb-run -a -s "-screen 0 1440x900x24" bash -ec '
    xterm -geometry 120x34+0+0 -bg "#101c2c" -fg "#e6f4ff" -fa "DejaVu Sans Mono" -fs 12 -e bash -c "cat $1.screen; sleep 8" &
    term=$!
    sleep 2
    import -window root -crop 1200x720+0+0 "${1%.log}.png"
    kill "$term" || true
  ' bash "$file"
done
