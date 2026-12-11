#!/usr/bin/env bash
set -u

BASE_URL="${MUSE_BRIDGE_URL:-https://誰的誰的誰的/muse-bridge/queue}"
TOKEN="${MUSE_BRIDGE_TOKEN:-我的我的我的}"
AUTH_HEADER="Authorization: Bearer ${TOKEN}"
POLL_INTERVAL="${POLL_INTERVAL:-5}"

ROOT_DIR="${HOME}/muse-bridge-http"
WORK_DIR="${ROOT_DIR}/work"
CLAIMED_DIR="${ROOT_DIR}/claimed"
mkdir -p "${WORK_DIR}" "${CLAIMED_DIR}"

if [ -z "${TOKEN}" ]; then
  echo "[pull-work] ERROR: MUSE_BRIDGE_TOKEN 未設定" >&2
  exit 1
fi

echo "[pull-work] 啟動背景輪詢迴圈 -> ${BASE_URL} (間隔 ${POLL_INTERVAL}s)"

while true; do
  tmp_list="${WORK_DIR}/.pending_list_$$.json"
  http_code="$(curl -sS --max-time 15 -o "${tmp_list}" -w "%{http_code}" \
    -H "${AUTH_HEADER}" "${BASE_URL}/pending" 2>/dev/null || echo "000")"

  if [ "${http_code}" != "200" ]; then
    echo "[pull-work] ERROR: 查詢 /pending 失敗 (HTTP ${http_code})" >&2
    rm -f "${tmp_list}"
    sleep "${POLL_INTERVAL}"
    continue
  fi

  ids="$(python3 -c '
import json, sys
try:
    with open(sys.argv[1], "r", encoding="utf-8") as fh:
        data = json.load(fh)
    if not isinstance(data, dict) or "ids" not in data or not isinstance(data["ids"], list):
        sys.exit(2)
    print("\n".join(str(x) for x in data["ids"][:20]))
except Exception:
    sys.exit(2)
' "${tmp_list}" 2>/dev/null)" || {
    echo "[pull-work] ERROR: /pending 回傳格式非預期 JSON" >&2
    rm -f "${tmp_list}"
    sleep "${POLL_INTERVAL}"
    continue
  }

  rm -f "${tmp_list}"

  if [ -n "${ids}" ]; then
    while IFS= read -r rid; do
      [ -z "${rid}" ] && continue

      if ! printf '%s' "${rid}" | grep -Eq '^[A-Za-z0-9_-]{1,128}$'; then
        echo "[pull-work] WARN: 略過格式異常的任務 ID: ${rid}" >&2
        continue
      fi

      if [ -f "${CLAIMED_DIR}/${rid}.claimed" ]; then
        continue
      fi

      order_file="${WORK_DIR}/${rid}_order.json"
      tmp_order="${order_file}.tmp.$$"
      item_code="$(curl -sS --max-time 20 -o "${tmp_order}" -w "%{http_code}" \
        -H "${AUTH_HEADER}" "${BASE_URL}/pending/${rid}" 2>/dev/null || echo "000")"

      if [ "${item_code}" != "200" ]; then
        echo "[pull-work] ERROR: 下載任務 ${rid} 失敗 (HTTP ${item_code})" >&2
        rm -f "${tmp_order}"
        continue
      fi

      mv "${tmp_order}" "${order_file}"
      : > "${CLAIMED_DIR}/${rid}.claimed"
      echo "[pull-work] 已下載任務: ${order_file}"
    done <<< "${ids}"
  fi

  sleep "${POLL_INTERVAL}"
done
