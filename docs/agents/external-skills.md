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

## earshot 技能与音频环境

阶段 7 的离线 SFX 烘焙与音频质检使用 [Leonxlnx/earshot](https://github.com/Leonxlnx/earshot)。它的技能是项目自有覆写版，随仓库跟踪，不由 `skills-lock.json` 恢复：

- `.claude/skills/earshot/SKILL.md` 与 `.agents/skills/earshot/SKILL.md` 内容一致，正文取自上游 `skills/earshot/SKILL.md`，末尾追加「PixelGameDemo 项目本地覆写规则」。
- 不运行 `npx skills add Leonxlnx/earshot` 或 `npx skills@1.11.0 install` 覆盖该目录；恢复核对用 `git diff --exit-code HEAD -- .agents/skills/earshot`。
- 音频边界（BGM 红线、SFX 经 `data/audio_spec.json` 与 `scripts/tools/bake_audio_sfx.py` 落盘、`check_audio_budget.py` 门禁）见[根目录 AGENTS.md](../../AGENTS.md#离线音频管线earshot边界)。

在仓库根目录创建轻量档隔离环境 `.venv-audio/`（已写入 `.gitignore`，仅含 `mcp` 与 `measure` 扩展，无需 ffmpeg 与大模型权重）：

```powershell
python -m venv .venv-audio
.venv-audio\Scripts\python -m pip install "earshot[mcp,measure] @ git+https://github.com/Leonxlnx/earshot"
.venv-audio\Scripts\earshot.exe doctor
```

必须按上述方式从 GitHub `Leonxlnx/earshot` 安装 `earshot[mcp,measure]`，不要执行 `pip install earshot`，PyPI 上的同名包是另一个无关项目。新检出或换工作树时只需重新创建 `.venv-audio/` 并重跑以上命令。如需接入 MCP 常驻进程，可在 `.mcp.json` 指向 `.venv-audio\Scripts\earshot.exe mcp` 并设置 `EARSHOT_THREADS=3`、`EARSHOT_OFFLINE=1`；`listen` 完整听觉档仅在复杂 `build` 调参时按需升级，升级前先按 `pip install torch --index-url https://download.pytorch.org/whl/cpu` 锁定 CPU 版 PyTorch。

## 分阶段启用

- **阶段 6** 从科技树、选档和暂停界面入手，核对焦点路径、触屏操作与状态更新。
- **阶段 7** 接入正式音频、瓦片、动画与美术 QA，在 Compatibility 渲染器验证像素效果。
- **阶段 8** 用设备采样定位瓶颈，复查双端导出。确定发布渠道后再按需追加 `itch-publish` 或 `steam-publish`，当前锁文件不含这两项。
