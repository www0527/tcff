#!/usr/bin/env bash
# 同目錄同主檔名並存多種副檔名（如 ai_3.png 與 ai_3.jpg）時，輸出成「主檔名.副檔名.webp」，避免互相覆蓋。

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
ASSET=${1:-$ROOT/asset}
CWEBP=${CWEBP:-/opt/homebrew/bin/cwebp}
[ -x "$CWEBP" ] || CWEBP=$(command -v cwebp || true)
if [ -z "$CWEBP" ] || [ ! -x "$CWEBP" ]; then
  echo "找不到 cwebp（macOS：brew install webp）" >&2
  exit 1
fi

# 蒐集網頁端的引用（路徑中的 %20 還原成空格），供判斷哪些輸出有人用
REFS=$(mktemp "${TMPDIR:-/tmp}/optimize-images-refs.XXXXXX")
trap 'rm -f "$REFS"' EXIT
(cd "$ROOT" && find . -type f \( -name '*.htm' -o -name '*.html' -o -name '*.js' -o -name '*.json' -o -name '*.css' \) \
  -not -path './asset/*' -not -path './scripts/*' -not -path './node_modules/*' -not -path './.git/*' -not -path './.claude/*' \
  -exec cat {} +) | sed 's/%20/ /g' > "$REFS"

is_referenced() {
  local rel=${1#"$ROOT"/}
  grep -qF -- "$rel" "$REFS"
}

MAIN_W=1600
MAIN_Q=90
THUMB_W=480
THUMB_Q=85

file_size() {
  if stat -f%z "$1" >/dev/null 2>&1; then stat -f%z "$1"; else stat -c%s "$1"; fi
}

image_width() {
  if command -v sips >/dev/null 2>&1; then
    sips -g pixelWidth "$1" 2>/dev/null | awk '/pixelWidth/ {print $2}'
  else
    identify -format '%w' "$1[0]" 2>/dev/null
  fi
}

# 非 sRGB 的內嵌色彩描述檔才保留，避免色偏；sRGB 與無描述檔的圖不帶，省下每檔數 KB
needs_icc() {
  command -v sips >/dev/null 2>&1 || return 1
  local p
  p=$(sips -g profile "$1" 2>/dev/null | sed -n 's/^ *profile: //p')
  case "$p" in
    ""|"<nil>"|sRGB*) return 1 ;;
    *) return 0 ;;
  esac
}

# 參數：來源 輸出 最寬 品質
encode() {
  local src=$1 out=$2 maxw=$3 q=$4 w
  local args="-quiet -q $q -m 6 -sharp_yuv -mt"
  w=$(image_width "$src")
  if [ -n "$w" ] && [ "$w" -gt "$maxw" ]; then
    args="$args -resize $maxw 0"
  fi
  if needs_icc "$src"; then
    args="$args -metadata icc"
  fi
  # shellcheck disable=SC2086
  "$CWEBP" $args "$src" -o "$out.tmp.webp" && mv "$out.tmp.webp" "$out"
}

has_sibling_ext() {
  local stem=$1 ext=$2 x lx
  local lext
  lext=$(printf '%s' "$ext" | tr 'A-Z' 'a-z')
  for x in png jpg jpeg; do
    [ "$x" = "$lext" ] && continue
    for lx in "$stem.$x" "$stem.$(printf '%s' "$x" | tr 'a-z' 'A-Z')"; do
      [ -f "$lx" ] && return 0
    done
  done
  return 1
}

total_src=0
total_main=0
total_thumb=0
count=0
skipped=0
fail=0
rows=""

while IFS= read -r -d '' src; do
  ext=${src##*.}
  stem=${src%.*}
  if has_sibling_ext "$stem" "$ext"; then
    base=$stem.$ext
  else
    base=$stem
  fi
  main=$base.webp
  thumb=${base}_s.webp

  if ! is_referenced "$main" && ! is_referenced "$thumb"; then
    skipped=$((skipped + 1))
    continue
  fi

  for pair in "$main:$MAIN_W:$MAIN_Q" "$thumb:$THUMB_W:$THUMB_Q"; do
    out=${pair%%:*}
    rest=${pair#*:}
    w=${rest%%:*}
    q=${rest#*:}
    is_referenced "$out" || continue
    if [ -f "$out" ] && [ "$out" -nt "$src" ]; then
      continue
    fi
    if ! encode "$src" "$out" "$w" "$q"; then
      echo "轉檔失敗：$src" >&2
      rm -f "$out.tmp.webp"
      fail=$((fail + 1))
    fi
  done

  s=$(file_size "$src")
  m=$(file_size "$main" 2>/dev/null || echo 0)
  t=$(file_size "$thumb" 2>/dev/null || echo 0)
  total_src=$((total_src + s))
  total_main=$((total_main + m))
  total_thumb=$((total_thumb + t))
  count=$((count + 1))
  rel=${src#"$ASSET"/}
  rows="$rows$(printf '%10d  %10d  %9d  %s' "$((s / 1024))" "$((m / 1024))" "$((t / 1024))" "$rel")
"
done < <(find "$ASSET" -type f \( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' \) -print0 | sort -z)

printf '%10s  %10s  %9s  %s\n' "原圖KB" "WebP主圖KB" "縮圖KB" "檔案"
printf '%s' "$rows"
echo "----"
printf '略過 %d 張原圖（其輸出都未被網頁引用）\n' "$skipped"
printf '共 %d 張；原圖合計 %d KB（%d MB）→ 主圖 %d KB（%d MB）+ 縮圖 %d KB（%d MB）\n' \
  "$count" "$((total_src / 1024))" "$((total_src / 1048576))" \
  "$((total_main / 1024))" "$((total_main / 1048576))" \
  "$((total_thumb / 1024))" "$((total_thumb / 1048576))"
[ "$fail" -eq 0 ] || { echo "有 $fail 個輸出失敗" >&2; exit 1; }
