#!/usr/bin/env python3
"""校验后调用 Orca worker-start，保留原始输出与退出码。"""

import argparse
import os
import subprocess
import sys

from require_agent_params import missing_agent_params


def main() -> int:
    parser = argparse.ArgumentParser(allow_abbrev=False, description=__doc__)
    parser.add_argument("--agent", required=True)
    parser.add_argument("--model", required=True)
    parser.add_argument("--effort", required=True)
    parser.add_argument("worker_args", nargs=argparse.REMAINDER, metavar="-- <Orca 参数>")
    args = parser.parse_args()

    missing = missing_agent_params(vars(args))
    if not args.agent.strip():
        missing.insert(0, "agent")
    if missing:
        parser.error("必须显式指定 " + "、".join(missing))
    if len(args.worker_args) < 2 or args.worker_args[0] != "--":
        parser.error("在 -- 后传入 Orca worker-start 的其余参数")

    worker_args = args.worker_args[1:]
    for argument in worker_args:
        if argument.partition("=")[0] in {"--agent", "--model", "--effort", "--terminal"}:
            parser.error("在 -- 前指定 agent、model、effort。此入口会启动新 worker")

    command = [
        os.environ.get("ORCA_CLI_COMMAND") or ("orca.exe" if os.name == "nt" else "orca"),
        "orchestration", "worker-start",
        "--agent", args.agent,
        "--model", args.model,
        "--effort", args.effort,
        *worker_args,
    ]
    try:
        return subprocess.run(command, check=False).returncode
    except OSError as error:
        print(f"无法启动 Orca：{error}", file=sys.stderr)
        return 127


if __name__ == "__main__":
    sys.stderr.reconfigure(encoding="utf-8")
    sys.exit(main())
