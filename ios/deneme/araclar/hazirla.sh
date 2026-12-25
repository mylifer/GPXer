#!/bin/sh
# Benzeticiyi açar, bu sırada süren derlemeyi bekler ve uygulamayı kurar.
# Benzetici 8 dakikada açılıyor: derleme bitince değil, onunla birlikte başlar.
# Yalnızca GitHub işinde çalışır (GH_TOKEN, GITHUB_*). UDID ve ID'yi sonraki adıma bırakır.
set -e
ID=com.mylifer.gpxer.tracker
UDID=$(xcrun simctl list devices available -j | python3 -c 'import json,sys; d=json.load(sys.stdin)["devices"]; print([x["udid"] for k in sorted(d) if "iOS" in k for x in d[k] if x["name"].startswith("iPhone")][-1])')
xcrun simctl boot "$UDID"
xcrun simctl bootstatus "$UDID" | grep -v "Waiting on" || true
date -u "+benzetici açık %T"
cd "$GITHUB_WORKSPACE"
i=0
until gh run download "$GITHUB_RUN_ID" -R "$GITHUB_REPOSITORY" -n uygulama 2>/dev/null; do
  i=$((i + 1))
  S=$(gh api "repos/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID/jobs?per_page=50" --jq '.jobs[] | select(.name == "Derleme") | .conclusion // ""' || true)
  case "$S" in failure | cancelled | timed_out | skipped) echo "derleme olmadı: $S"; exit 1 ;; esac
  [ $i -lt 150 ] || { echo "derleme gelmedi"; exit 1; }
  sleep 10
done
date -u "+uygulama geldi %T"
tar -xzf uygulama.tgz
xcrun simctl install "$UDID" GPXerTracker.app
xcrun simctl privacy "$UDID" grant location-always $ID
xcrun simctl privacy "$UDID" grant motion $ID || true
{ echo "UDID=$UDID"; echo "ID=$ID"; } >> "$GITHUB_ENV"
