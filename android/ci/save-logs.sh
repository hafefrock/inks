#!/usr/bin/env bash
# Menyimpan ringkasan log build ke branch "android-logs" supaya bisa dibaca
# tanpa membuka halaman Actions. Dipanggil oleh workflow dengan if: always().
# Butuh env: GH_TOKEN, STATUS, W, LOG.
set +e

: "${W:=/build}"
: "${LOG:=$W/build.log}"
D="$W/logs"
rm -rf "$D"
mkdir -p "$D"

{
  echo "status: ${STATUS:-unknown}"
  echo "run: $GITHUB_SERVER_URL/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID"
  echo "commit: $GITHUB_SHA"
  date -u
} > "$D/status.txt"

[ -f "$LOG" ] && tail -n 800 "$LOG" > "$D/build-tail.txt"
for ml in "$W"/gtk/.pixiewood/bin-*/meson-logs/meson-log.txt; do
  [ -f "$ml" ] && tail -n 300 "$ml" > "$D/meson-log-tail.txt"
done

# Simbol pustaka (untuk menerjemahkan alamat di log crash), lewati jika terlalu besar.
for s in "$W"/symbols-*.tar.xz; do
  [ -f "$s" ] || continue
  if [ "$(stat -c %s "$s")" -lt 95000000 ]; then
    cp "$s" "$D/"
  else
    echo "simbol terlalu besar, dilewati: $(basename "$s")" >> "$D/status.txt"
  fi
done

cd "$D" || exit 0
git init -q -b android-logs .
git config user.name "github-actions[bot]"
git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
git add -A
git commit -q -m "Log build $GITHUB_RUN_ID (${STATUS:-unknown})"
git push -q -f "https://x-access-token:${GH_TOKEN}@github.com/${GITHUB_REPOSITORY}.git" HEAD:android-logs
