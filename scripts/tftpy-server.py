#!/usr/bin/env python3

import argparse
import logging
import signal
import sys
from pathlib import Path

import tftpy
from tftpy.TftpStates import TftpState


def parse_args():
    parser = argparse.ArgumentParser(
        description="TFTP server compatible with the RAX3000M OpenWrt U-Boot request"
    )
    parser.add_argument("--listen", default="192.168.1.254")
    parser.add_argument("--port", type=int, default=69)
    parser.add_argument("--root", required=True)
    parser.add_argument("--log", default="/private/tmp/rax3000m-tftpy.log")
    return parser.parse_args()


def enable_uboot_timeout_option():
    original = TftpState.returnSupportedOptions

    def supported_options(state, options):
        accepted = original(state, options)
        if "timeout" in options:
            timeout = int(options["timeout"])
            if 1 <= timeout <= 255:
                accepted["timeout"] = str(timeout)
        return accepted

    TftpState.returnSupportedOptions = supported_options


def main():
    args = parse_args()
    root = Path(args.root).resolve()
    if not root.is_dir():
        raise SystemExit(f"TFTP root does not exist: {root}")

    logging.basicConfig(
        filename=args.log,
        level=logging.DEBUG,
        format="%(asctime)s %(levelname)s %(name)s: %(message)s",
    )
    enable_uboot_timeout_option()
    server = tftpy.TftpServer(str(root))

    def stop_server(_signum, _frame):
        server.stop(now=True)

    signal.signal(signal.SIGTERM, stop_server)
    signal.signal(signal.SIGINT, stop_server)

    try:
        server.listen(args.listen, args.port, timeout=1, retries=5)
    except Exception:
        logging.exception("TFTP server failed")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
