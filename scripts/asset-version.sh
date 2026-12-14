#!/usr/bin/env bash
# 版本號取自檔案內容：內容一變網址就跟著換，瀏覽器會略過已快取的舊檔、改抓新網址。

set -u

usage() {
  cat <<'EOF'
用法：bash scripts/asset-version.sh [--check]
  給根目錄 *.htm、*.html 裡指向 css/、js/、component/ 的 CSS／JS 引用加上 ?v=<sha256 前 10 碼>。

  （無參數）  改寫 HTML，補上或更新版本號
  --check     只檢查，不改檔；有缺或過期的版本號時結束碼為 1
  -h, --help  顯示這段說明

被引用的檔案不存在時印出警告並跳過該筆；頁面無法讀取或改寫時照樣處理其他頁面。兩種情況最後結束碼都為 1。
EOF
}

ROOT=$(cd "$(dirname "$0")/.." && pwd)
MODE=write
case "${1:-}" in
  "") ;;
  --check) MODE=check ;;
  -h|--help) usage; exit 0 ;;
  *) echo "未知參數：${1}" >&2; usage >&2; exit 2 ;;
esac

if command -v shasum >/dev/null 2>&1; then
  sha256() { shasum -a 256 "$1" | cut -c1-10; }
elif command -v sha256sum >/dev/null 2>&1; then
  sha256() { sha256sum "$1" | cut -c1-10; }
else
  echo "找不到 shasum 或 sha256sum" >&2
  exit 1
fi
command -v perl >/dev/null 2>&1 || { echo "找不到 perl" >&2; exit 1; }

cd "$ROOT" || exit 1

set --
for f in *.htm *.html; do
  [ -f "$f" ] || continue
  set -- "$@" "$f"
done
if [ $# -eq 0 ]; then
  echo "根目錄找不到 .htm／.html 檔" >&2
  exit 1
fi

# 前置的 (?<![\w-]) 排除 data-src= 等屬性；結尾必須接引號，排除 .json
PATTERN='(?<![\w-])((?:href|src)=")((?:css|js|component)/[^"?]+\.(?:css|js))(?:\?v=([^"]*))?"'

# 對照表每行「路徑<TAB>雜湊」，透過環境變數交給 perl，避免把路徑嵌進 regex
export AV_PATTERN="$PATTERN"
TAB=$(printf '\t')
MAP=""
MISSING=""
OPENFAIL=0
# perl 開不了檔只會警告、結束碼仍為 0，所以攔下警告改回 1
PERL_ERR='BEGIN { $SIG{__WARN__} = sub { $bad = 1; print STDERR @_ } } END { $? = 1 if $bad }'
REFS=$(perl -ne "$PERL_ERR"' BEGIN { $re = qr/$ENV{AV_PATTERN}/ } while (/$re/g) { print "$2\n" }' "$@") || OPENFAIL=1
REFS=$(printf '%s\n' "$REFS" | sort -u)
while IFS= read -r p; do
  [ -n "$p" ] || continue
  if [ ! -f "$p" ]; then
    echo "警告：${p} 不存在，跳過" >&2
    MISSING="$MISSING $p"
    continue
  fi
  MAP="${MAP}${p}${TAB}$(sha256 "$p")
"
done <<EOF2
$REFS
EOF2
export AV_MAP="$MAP"

PERL_MAP='BEGIN { for (split /\n/, $ENV{AV_MAP}) { my ($p, $v) = split /\t/; $h{$p} = $v } $re = qr/$ENV{AV_PATTERN}/ }'

# 輸出兩種行：F<TAB>要改寫的頁面（每頁一次）、M<TAB>給人看的訊息；檔名另列，免得從訊息反推時被檔名裡的冒號切錯
RAW=$(perl -ne "$PERL_ERR $PERL_MAP"'
  while (/$re/g) {
    next unless exists $h{$2};
    my $m;
    if (!defined $3) { $m = "$2 缺版本號（應為 $h{$2}）" }
    elsif ($3 ne $h{$2}) { $m = "$2 版本號過期（$3，應為 $h{$2}）" }
    next unless defined $m;
    print "F\t$ARGV\n" unless $seen{$ARGV}++;
    print "M\t$ARGV:$.: $m\n";
  }
  close ARGV if eof' "$@") || OPENFAIL=1
STALE=$(printf '%s\n' "$RAW" | sed -n "s/^M${TAB}//p")

report_problems() {
  local rc=0
  if [ -n "$MISSING" ]; then
    echo "有被引用的檔案不存在：${MISSING# }" >&2
    rc=1
  fi
  if [ "$OPENFAIL" = 1 ]; then
    echo "有頁面無法讀取或改寫，見上方 perl 的訊息" >&2
    rc=1
  fi
  return $rc
}

if [ -z "$STALE" ]; then
  report_problems || exit 1
  echo "版本號皆為最新"
  exit 0
fi

if [ "$MODE" = check ]; then
  echo "$STALE"
  report_problems
  exit 1
fi

# 檔名可能含空白，逐行放回位置參數；只改寫有過期引用的頁面
set --
while IFS= read -r f; do
  [ -n "$f" ] && set -- "$@" "$f"
done <<EOF3
$(printf '%s\n' "$RAW" | sed -n "s/^F${TAB}//p")
EOF3
perl -pi -e "$PERL_ERR $PERL_MAP"' s/$re/exists $h{$2} ? "$1$2?v=$h{$2}\"" : $&/ge' "$@" || OPENFAIL=1
echo "$STALE" | sed "s/缺版本號（應為 /已加上版本號（/; s/版本號過期（\(.*\)，應為 /已更新版本號（\1 → /"
echo "已改寫 $(echo "$STALE" | wc -l | tr -d ' ') 處引用"
report_problems || exit 1
