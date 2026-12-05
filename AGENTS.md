# AGENTS.md

横版 2D 像素风动作冒险 Roguelike。引擎为 **Godot 4.x + GDScript**，渲染后端固定 **Compatibility**（低端设备优先）。选型理由见 `docs/ADRs/0001-engine-choice.md`。

## 语言约定

项目文档、issue、commit message 使用**简体中文**；代码标识符、引擎 API、文件路径保持英文。术语在 `GLOSSARY.md` 中以「中文 (English)」形式记录，例如 **土狼时间 (coyote time)**。

## 第一原则

**流畅永远高于堆砌视觉效果。** 任何新增特效、粒子、弹道数量之前，先证明它不会破坏目标帧率与体积预算。

## 文档位置

| 目录 | 用途 |
|---|---|
| `docs/plans/` | 构想、启动计划、迭代计划 |
| `docs/research/` | 技术调研，每条结论附一手来源 |
| `docs/ADRs/` | 架构与选型决策，命名 `NNNN-slug.md` |
| `docs/grilling/` | 需求访谈记录 |
| `docs/specs_and_tickets/` | 规格与任务拆分（运行时以 issue tracker 为准） |
| `docs/created_by_human/` | 用户手写资料，不作为 agent 产出维护 |
| `docs/archived/` | 已废弃但保留追溯的文档 |

## Agent skills

### Issue tracker

Issues 与该 repo 的 GitHub Issues（`Endercloud001/PixelGameDemo`），通过 `gh` CLI 操作。见 `docs/agents/issue-tracker.md`。

### Triage labels

使用五个默认 triage 角色标签，标签名与角色名一致。见 `docs/agents/triage-labels.md`。

### Domain docs

单上下文布局：根目录 `GLOSSARY.md`，ADR 在 `docs/ADRs/`。见 `docs/agents/domain.md`。

### 子代理派发

派发任何子代理前，先加载 skill `subagent-dispatch`（`.claude/skills/subagent-dispatch/SKILL.md`）：路由表、原子化、语境声明、回报契约都在里面。issue 依赖边用 `scripts/sync_issue_deps.py` 同步，不手敲。

## 已明确排除的技术

- **ASTC / Basis Universal**：对像素风小图，磁盘上比调色板 PNG 更大，而显存占用不是瓶颈；且 Compatibility 渲染器下高质量压缩开关不生效。
- **Texture Carving**：非通用术语，查到的唯一学术来源指向 3D UV 网格贴图压缩，与本项目无关。

详见 `docs/research/engine_and_tech_survey.md` 第 4.5 节与第 5 节。
