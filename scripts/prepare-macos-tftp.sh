#!/bin/zsh

set -euo pipefail

SCRIPT_DIR="${0:A:h}"
REPO_DIR="${SCRIPT_DIR:h}"
VENV="/private/tmp/rax3000m-tftp-venv"
TFTP_ROOT="/private/tmp/rax3000m-tftp-root"
SOURCE="${REPO_DIR}/firmware/openwrt-25.12.5-mediatek-filogic-cmcc_rax3000m-initramfs-recovery.itb"
TARGET="${TFTP_ROOT}/openwrt-mediatek-filogic-cmcc_rax3000m-initramfs-recovery.itb"
EXPECTED_SHA="904c75334ac49ae190cf8e3d6c168e62c801d7966ac8005696cc2830ad8a8c4f"

if [[ ! -f "${SOURCE}" ]]; then
  print -u2 "缺少恢复镜像：${SOURCE}"
  print -u2 "请先按 README 第 1 节从 OpenWrt 官方目录下载。"
  exit 1
fi

actual_sha="$(/usr/bin/shasum -a 256 "${SOURCE}" | /usr/bin/awk '{print $1}')"
if [[ "${actual_sha}" != "${EXPECTED_SHA}" ]]; then
  print -u2 "恢复镜像 SHA256 不匹配：${actual_sha}"
  exit 1
fi

if [[ ! -x "${VENV}/bin/python" ]]; then
  /usr/bin/python3 -m venv "${VENV}"
fi

if ! "${VENV}/bin/python" -c 'import tftpy' >/dev/null 2>&1; then
  "${VENV}/bin/python" -m pip install --disable-pip-version-check tftpy
fi

/bin/mkdir -p "${TFTP_ROOT}"
/usr/bin/install -m 0644 "${SOURCE}" "${TARGET}"

print "TFTP 环境准备完成"
print "Python: ${VENV}/bin/python"
print "Root:   ${TFTP_ROOT}"
print "File:   ${TARGET}"
print "SHA256: ${actual_sha}"
print "下一步：./scripts/start-macos-tftp.sh"
