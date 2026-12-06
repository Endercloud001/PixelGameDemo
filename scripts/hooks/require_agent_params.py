#!/usr/bin/env python3
"""校验显式派发参数，并适配 Claude PreToolUse 的标准输入。"""

import json
import sys

# 自带默认模型，或忽略 model 覆盖的子代理，不参与门禁
ALLOW_DEFAULT = {
    "Explore",
    "Plan",
    "claude-code-guide",
    "statusline-setup",
    "output-style-setup",
    "fork",
}


def missing_agent_params(params: dict) -> list[str]:
    return [
        field
        for field in ("model", "effort")
        if not isinstance(params.get(field), str) or not params[field].strip()
    ]


def main() -> int:
    try:
        payload = json.load(sys.stdin.buffer)
    except (ValueError, UnicodeError):
        print("派发被拦截：hook 输入不是有效的 JSON。", file=sys.stderr)
        return 2
    if not isinstance(payload, dict) or not isinstance(payload.get("tool_name"), str):
        print("派发被拦截：hook 输入缺少工具名称。", file=sys.stderr)
        return 2

    if payload.get("tool_name") not in ("Agent", "Task"):
        return 0

    tool_input = payload.get("tool_input")
    if not isinstance(tool_input, dict):
        print("派发被拦截：tool_input 必须是对象。", file=sys.stderr)
        return 2
    agent_type = tool_input.get("subagent_type")
    if isinstance(agent_type, str) and agent_type in ALLOW_DEFAULT:
        return 0

    missing = missing_agent_params(tool_input)
    if not missing:
        return 0

    sys.stderr.write(
        "派发被拦截：未显式指定 " + "、".join(missing) + "。\n"
        "查阅 docs/agents/subagent-dispatch.md，补全参数后重试。\n"
    )
    return 2


if __name__ == "__main__":
    sys.stderr.reconfigure(encoding="utf-8")
    sys.exit(main())
