#!/usr/bin/env bash
# .htaccess 是否生效從 repo 看不出來，只能實際讀正式站回傳的標頭確認。

set -u

usage() {
  cat <<'EOF'
用法：bash scripts/check-cache-headers.sh [網址]
  唯讀檢查網站回傳的 Cache-Control 是否與 .htaccess 的設定一致；只發 GET 請求，會跟隨最多 5 次轉址。
  網址預設 https://www.tcffilter.com

  -h, --help  顯示這段說明

結束碼：0 全部符合；1 有 HTTP 狀態或 Cache-Control 不符合；2 有網址連不上。
EOF
}

case "${1:-}" in
  -h|--help) usage; exit 0 ;;
  -*) echo "未知參數：${1}" >&2; usage >&2; exit 2 ;;
esac

BASE=${1:-https://www.tcffilter.com}
BASE=${BASE%/}
command -v curl >/dev/null 2>&1 || { echo "找不到 curl" >&2; exit 1; }

FAIL=0
STATUSFAIL=0
NETFAIL=0
ERRF=$(mktemp "${TMPDIR:-/tmp}/check-cache-headers.XXXXXX") || exit 1
trap 'rm -f "$ERRF"' EXIT

check() {
  local path=$1 want=$2 headers rc last code cc
  # GET 而非 HEAD：部分伺服器設定對 HEAD 回的標頭不同；stderr 另存，免得錯誤訊息混進標頭
  headers=$(curl -sS -L --max-redirs 5 -o /dev/null -D - --max-time 15 "${BASE}${path}" 2>"$ERRF")
  rc=$?
  if [ "$rc" != 0 ]; then
    echo "連線失敗  ${path}：$(head -1 "$ERRF")（curl 結束碼 ${rc}）"
    NETFAIL=1
    return
  fi
  headers=$(printf '%s\n' "$headers" | tr -d '\r')
  # -L 會印出每一跳的標頭，只看最後一跳，免得拿到轉址回應的 Cache-Control
  last=$(printf '%s\n' "$headers" | awk 'toupper($1) ~ /^HTTP\// {b=""} {b=b $0 "\n"} END {printf "%s", b}')
  code=$(printf '%s\n' "$last" | awk 'toupper($1) ~ /^HTTP\// {print $2; exit}')
  if [ -z "$code" ]; then
    echo "連線失敗  ${path}：回應中沒有 HTTP 狀態列"
    NETFAIL=1
    return
  fi
  if [ "$code" != 200 ]; then
    echo "不符合  ${path}：HTTP 狀態 ${code}（已跟隨轉址），預期 200"
    STATUSFAIL=1
    return
  fi
  # 同一回應可能有多行 Cache-Control，瀏覽器會合併成一個值，這裡也以逗號合併後再比對
  cc=$(printf '%s\n' "$last" | sed -n 's/^[Cc][Aa][Cc][Hh][Ee]-[Cc][Oo][Nn][Tt][Rr][Oo][Ll]:[[:space:]]*//p' |
    awk 'NR > 1 {printf ", "} {sub(/[[:space:]]+$/, ""); printf "%s", $0}')
  if [ -z "$cc" ]; then
    echo "不符合  ${path}：沒有 Cache-Control，預期含 ${want}"
    FAIL=1
  else
    case "$cc" in
      *"$want"*) echo "符合    ${path}：Cache-Control: ${cc}" ;;
      *) echo "不符合  ${path}：Cache-Control: ${cc}，預期含 ${want}"; FAIL=1 ;;
    esac
  fi
}

echo "檢查 ${BASE}"
check / no-cache
check /product.htm no-cache
check /css/style.css no-cache
check /component/site-header.js no-cache
check /images/s11.png max-age=2592000

if [ "$NETFAIL" = 1 ]; then
  echo
  echo "有網址連不上，請確認網址與網路後再檢查" >&2
  exit 2
fi
if [ "$STATUSFAIL" = 1 ]; then
  echo >&2
  echo "有網址轉址後的 HTTP 狀態不是 200，請確認網址與檔案路徑" >&2
fi
if [ "$FAIL" = 1 ]; then
  cat >&2 <<'EOF'

有 Cache-Control 不符合，可能原因：
  1. .htaccess 沒上傳到網站根目錄（DocumentRoot）
  2. Apache 的 <Directory> 設定是 AllowOverride None，.htaccess 被忽略（Header 指令至少需要 AllowOverride FileInfo）
  3. mod_headers 沒啟用（sudo a2enmod headers 後 reload apache2）
EOF
fi
if [ "$STATUSFAIL" = 1 ] || [ "$FAIL" = 1 ]; then
  exit 1
fi
echo "全部符合"
