#!/usr/bin/env bash
# Used by .github/workflows/next-dojo.yml: updates the Next dojo card ROUNDS times, INTERVAL seconds apart,
# and starts the weekend results jobs (see start_weekend_jobs).
# Each round: one start.gg lookup (npm run next-dojo); next-dojo.json is uploaded only when it differs from
# the live file. A failed round only logs a warning; the card keeps its last data and the next round retries.
set -u
SITE="https://fgdojo.stek.world"
BUCKET="s3://fgdojo.stek.world"
STARTED=""

# Results after the dojo. GitHub often drops scheduled runs, so this chain (which does run every 30 minutes)
# also starts the weekend jobs: on Saturday, Sunday and Monday (Brussels time) the results deploy in the
# 21:00 hour and the next-event update (adds the next dojo) in the 22:00 hour. Once per hour per run; a rare
# second start (the hour spans two chain runs) only repeats a harmless deploy.
start_weekend_jobs() {
  local day hour workflow key
  day=$(TZ=Europe/Brussels date +%u) # 1 = Monday ... 7 = Sunday
  hour=$(TZ=Europe/Brussels date +%H)
  case "$day" in 6 | 7 | 1) ;; *) return 0 ;; esac
  case "$hour" in
    21) workflow="deploy.yml" ;;
    22) workflow="update-next-event.yml" ;;
    *) return 0 ;;
  esac
  key="$(TZ=Europe/Brussels date +%F)-${hour}"
  [ "$STARTED" = "$key" ] && return 0
  if gh workflow run "$workflow" --ref main; then
    echo "Started ${workflow} (weekend results)."
    STARTED="$key"
  else
    echo "::warning::Could not start ${workflow}; retrying next round."
  fi
}

for round in $(seq 1 "$ROUNDS"); do
  echo "::group::Round ${round}/${ROUNDS} ($(date -u +%H:%M) UTC)"
  if npm run --silent next-dojo; then
    if curl -fsS "${SITE}/data/next-dojo.json" -o live.json && cmp -s live.json public/data/next-dojo.json; then
      echo "No change."
    elif aws s3 cp public/data/next-dojo.json "${BUCKET}/data/next-dojo.json" \
      --cache-control "no-cache" --content-type "application/json"; then
      echo "Uploaded."
    else
      echo "::warning::Upload of next-dojo.json failed; retrying next round."
    fi
  else
    echo "::warning::start.gg lookup failed; the card keeps its last data."
  fi
  start_weekend_jobs
  echo "::endgroup::"
  if [ "$round" -lt "$ROUNDS" ]; then sleep "$INTERVAL"; fi
done
