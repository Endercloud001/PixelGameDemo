#!/usr/bin/env python3
"""PreToolUse 门禁：Agent 调用必须显式传 model 与 effort。

由 .claude/settings.json 的 PreToolUse hook 调用，工具调用 JSON 从 stdin 读入。
退出码 2 = 拦截，stderr 文本会回传给主代理。
"""

import json
import sys

# Windows 控制台默认按 GBK 写 stderr，harness 按 UTF-8 读，会成乱码
try:
    sys.stderr.reconfigure(encoding="utf-8")
except Exception:
    pass

# 自带默认模型，或忽略 model 覆盖的子代理，不参与门禁
ALLOW_DEFAULT = {
    "Explore",
    "Plan",
    "claude-code-guide",
    "statusline-setup",
    "output-style-setup",
    "fork",
}


def main() -> int:
    try:
        payload = json.load(sys.stdin)
    except Exception:
        # hook 自身读不到输入时放行，不让门禁变成随机故障源
        return 0

    if payload.get("tool_name") not in ("Agent", "Task"):
        return 0

    tool_input = payload.get("tool_input") or {}
    if tool_input.get("subagent_type") in ALLOW_DEFAULT:
        return 0

    missing = [k for k in ("model", "effort") if not tool_input.get(k)]
    if not missing:
        return 0

    sys.stderr.write(
        "派发被拦截：未显式指定 " + "、".join(missing) + "。\n"
        "按 skill subagent-dispatch 的路由表补全后重试。\n"
        f"当前 subagent_type={tool_input.get('subagent_type', '<未指定>')}\n"
    )
    return 2


if __name__ == "__main__":
    sys.exit(main())
