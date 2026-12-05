#!/usr/bin/env sh
# Regenerates the README screenshots in docs/ from the sample calendars. Run it after
# any change that alters how the calendar looks, and commit the images with it. Same
# prerequisites as render.mjs (see ci.sh). The date is fixed, so "today" and the sample
# events (sample-data.mjs) stay put and only real changes show up in the images.
# frame.mjs then puts each screen in TRMNL's device frame (TRMNL X, OG or Frame).
set -eu
cd "$(dirname "$0")"
docs=../docs
raw=out/docs
mkdir -p "$raw"
# The sample calendars with Mark's work calendar (render.mjs --work, same M: prefix and
# color) on a "Usual week", so the preview shows only its changes and days off
common="--strict --tz Europe/Amsterdam --now 2026-09-30 --set weather_entity=weather.forecast_home --set weather_temperatures=high_low \
    --work --set calendar_labels=-,M:,S:,M: --set calendar_colors=gray-35,white,gray-60,white"
usual="calendar_usual_week=-,-,-,Mon-Thu 08:30-17:00"

# shellcheck disable=SC2086 # $common is a list of arguments
node render.mjs $common --set "$usual" --out "$raw/preview.png"
# shellcheck disable=SC2086
node render.mjs $common --set "$usual" --device og --out "$raw/preview-1bit.png"
# shellcheck disable=SC2086
node render.mjs $common --set "$usual" --device og2 --out "$raw/preview-2bit.png"
# The TRMNL Frame (Spectra 6) as TRMNL.com's Plugin Merge recipe draws it, with the colours
# Google Calendar shares (--shared-colors) as the calendars' defaults.
# shellcheck disable=SC2086
node render.mjs --strict --tz Europe/Amsterdam --now 2026-09-30 --device frame --shared-colors --merge-weather trmnl \
    --set weather_temperatures=high_low --work --set calendar_labels=-,M:,S:,M: --set "$usual" --out "$raw/preview-frame.png"
# The TRMNL OG B/W/R/Y (black, white, red and yellow inks), drawn the same way
# shellcheck disable=SC2086
node render.mjs --strict --tz Europe/Amsterdam --now 2026-09-30 --device bwry --shared-colors --merge-weather trmnl \
    --set weather_temperatures=high_low --work --set calendar_labels=-,M:,S:,M: --set "$usual" --out "$raw/preview-bwry.png"
rm -f "$raw"/preview*.html

node frame.mjs --model x "$raw/preview.png" "$docs/preview.png"
node frame.mjs --model og "$raw/preview-1bit.png" "$docs/preview-1bit.png"
node frame.mjs --model og "$raw/preview-2bit.png" "$docs/preview-2bit.png"
node frame.mjs --model frame "$raw/preview-frame.png" "$docs/preview-frame.png"
node frame.mjs --model og "$raw/preview-bwry.png" "$docs/preview-bwry.png"
