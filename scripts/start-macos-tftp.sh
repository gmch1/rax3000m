#!/bin/zsh

set -euo pipefail

SCRIPT_DIR="${0:A:h}"
VENV="/private/tmp/rax3000m-tftp-venv"
TFTP_ROOT="/private/tmp/rax3000m-tftp-root"
SERVER="${SCRIPT_DIR}/tftpy-server.py"
LISTEN_IP="${RAX3000M_TFTP_IP:-192.168.1.254}"
LOG_FILE="/private/tmp/rax3000m-tftpy.log"

if [[ ! -x "${VENV}/bin/python" || ! -d "${TFTP_ROOT}" ]]; then
  print -u2 "TFTP 环境尚未准备，请先运行 ./scripts/prepare-macos-tftp.sh"
  exit 1
fi

print "将在 ${LISTEN_IP}:69/UDP 启动 TFTP，按 Ctrl-C 停止。"
print "日志：${LOG_FILE}"

exec /usr/bin/sudo "${VENV}/bin/python" "${SERVER}" \
  --listen "${LISTEN_IP}" \
  --port 69 \
  --root "${TFTP_ROOT}" \
  --log "${LOG_FILE}"
