#!/bin/zsh
# Record a list of presets on the real headset through the running app's remote API and print what came out.
# usage: scripts/test-matrix.sh <token> "aspect tier fps bitrate [stereo 0|1]" ...
#   e.g. scripts/test-matrix.sh abc123 "16:9 2 60 60" "1:1 1 30 60" "16:9 0 60 60 1"
# Each clip records SECS seconds (default 5) after the app reports recording.
# The app must be running (scripts/bundle.sh --open) and the headset connected + awake + not in use.
T=$1; shift; B="http://127.0.0.1:5398"
st() { curl -s "$B/api/status?t=$T" | /usr/bin/python3 -c "import json,sys;d=json.load(sys.stdin);print(d['recording'],d['busy'],d['msg'])"; }
for spec in "$@"; do
  set -- ${=spec}
  curl -s -X POST "$B/api/set?t=$T&stereo=${5:-0}" >/dev/null   # stereo first: it resets the tier
  curl -s -X POST "$B/api/set?t=$T&aspect=$1&tier=$2&fps=$3&bitrate=$4&framing=wide&stereo=${5:-0}" >/dev/null
  curl -s -X POST "$B/api/start?t=$T" >/dev/null
  for i in {1..30}; do sleep 0.3; [[ $(st) == "True"* ]] && break; done   # wait until really recording
  sleep ${SECS:-5}
  curl -s -X POST "$B/api/stop?t=$T" >/dev/null
  for i in {1..60}; do sleep 2; s=$(st); [[ $s == "False False"* ]] && break; done
  echo "$spec → ${s#False False }"
done
