#!/usr/bin/env bash
# 検証用シミュレーターを用意して UDID を出力する（iPhone 13 相当の 6.1 インチを優先）
set -euo pipefail
source "$(dirname "$0")/lib.sh"
udid=$(xcrun simctl list devices available -j | python3 -c "
import json,sys; n=sys.argv[1]
for rt,devs in json.load(sys.stdin)['devices'].items():
  for d in devs:
    if d['name']==n and 'iOS' in rt: print(d['udid']); sys.exit()" "$SIM_NAME")
if [ -z "$udid" ]; then
  rt=$(xcrun simctl list runtimes -j | python3 -c "import json,sys; r=[x for x in json.load(sys.stdin)['runtimes'] if x['platform']=='iOS' and x['isAvailable']]; print(r[-1]['identifier'])")
  dt=$(xcrun simctl list devicetypes -j | python3 -c "
import json,sys; t=json.load(sys.stdin)['devicetypes']; names=[x['name'] for x in t]
for want in ['iPhone 13','iPhone 14','iPhone 16e','iPhone 17e','iPhone 17']:
  if want in names: print([x['identifier'] for x in t if x['name']==want][0]); break")
  udid=$(xcrun simctl create "$SIM_NAME" "$dt" "$rt")
fi
echo "$udid"
