#!/usr/bin/env python3
"""校验后调用 Orca worker-start，保留原始输出与退出码。

退出码契约：
* 2：参数缺失或格式错误，包括在 ``--`` 后夹带受管参数；
* 127：Orca 不可用（可执行文件无法启动）；
* 其他：透传 Orca 的退出码，例如余额不足、选择器失效。

``--`` 之后的参数以列表原样交给 ``subprocess.run``，不经 shell，正文里的
中文、空格、JSON 与双引号不会在传输层被二次解析。长正文请走 ``--spec-file``。
"""

import argparse
import os
import subprocess
import sys

from require_agent_params import missing_agent_params

EXIT_ORCA_UNAVAILABLE = 127
MANAGED_OPTIONS = {"--agent", "--model", "--effort", "--terminal"}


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
        if argument.partition("=")[0] in MANAGED_OPTIONS:
            parser.error(
                "受管参数 --agent/--model/--effort/--terminal 不能出现在 -- 之后，"
                "本入口会启动新 worker"
            )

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
        print(
            f"无法启动 Orca（退出码 {EXIT_ORCA_UNAVAILABLE}）：{error}。"
            "请检查 ORCA_CLI_COMMAND 与 PATH。",
            file=sys.stderr,
        )
        return EXIT_ORCA_UNAVAILABLE


if __name__ == "__main__":
    sys.stderr.reconfigure(encoding="utf-8")
    sys.exit(main())
