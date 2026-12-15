# 外部游戏开发技能

从 [awesome-gamedev-agent-skills](https://github.com/gamedev-skills/awesome-gamedev-agent-skills) 选取阶段 6–8 需要的 19 个技能。只加载当前子系统的参考资料，控制上下文占用。切换领域时才调用 `router`，同一张票内不重复路由。阶段流程、验收和 Godot 4.3.stable 兼容规则见[根目录 AGENTS.md](../../AGENTS.md)。

## 在新检出或新工作树中恢复

准备 Node.js 22.20+、npm 和 Git。在仓库根目录执行下列命令，PowerShell 与 Bash 通用。它按 [skills-lock.json](../../skills-lock.json) 中的上游提交和内容哈希重新安装项目副本，`--force` 会覆盖已有的同名外部技能。

```sh
npx --yes skills@1.11.0 install --agent codex --frozen-lockfile --force
```

安装后在新会话中加载技能。用以下命令核对清单和项目自有技能。

```sh
npx skills list
git diff --exit-code HEAD -- .agents/skills/pixelgame-stage-start .agents/skills/pixelgame-stage-closeout
```

清单应包含下表 19 项及 `pixelgame-stage-start`、`pixelgame-stage-closeout`，第二条命令应无输出并返回 0。Git 跟踪这两个自有目录和锁文件，忽略 `.agents/skills/` 下的外部副本。只指定 `codex`，无需全局安装或创建其他代理的链接。

## 按任务选用

| 类别 | 技能 | 用途 |
| --- | --- | --- |
| 路由 | `router` | 为新子系统选择参考技能 |
| Godot 2D | `godot-ui-control`、`godot-signals-groups` | 控件布局、焦点与信号连接 |
| Godot 2D | `godot-nodes-scenes`、`godot-resources` | 场景拆分、资源共享与隔离 |
| Godot 2D | `godot-2d-movement`、`godot-physics` | 移动、碰撞与物理步进 |
| Godot 2D | `godot-audio`、`godot-animation` | 音频总线、播放与动画同步 |
| Godot 2D | `godot-tilemap`、`godot-shaders` | 瓦片层与像素着色器 |
| Godot 2D | `godot-export` | Windows 和 Android 导出 |
| 跨引擎 | `game-ui-ux`、`audio-design` | 双端交互、混音与响度设计 |
| 跨引擎 | `create-game-assets` | 仅做栅格图 QA、许可与 AI 披露记录 |
| 跨引擎 | `shader-programming`、`performance-optimization` | 着色原理、性能采样与瓶颈定位 |
| 品类与手感 | `roguelike`、`game-feel` | 局内外成长节奏与操作反馈 |

## 分阶段启用

- **阶段 6** 从科技树、选档和暂停界面入手，核对焦点路径、触屏操作与状态更新。
- **阶段 7** 接入正式音频、瓦片、动画与美术 QA，在 Compatibility 渲染器验证像素效果。
- **阶段 8** 用设备采样定位瓶颈，复查双端导出。确定发布渠道后再按需追加 `itch-publish` 或 `steam-publish`，当前锁文件不含这两项。
