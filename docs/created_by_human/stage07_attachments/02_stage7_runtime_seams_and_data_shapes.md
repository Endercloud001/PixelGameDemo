# 阶段 7 运行时脚本与数据形状接缝设计

本文基于 `Endercloud001/PixelGameDemo`（`main@6c8d620`）的当前代码边界编写，说明在批量投入阶段 7 美术与音频资产前，需要优先打通的 4 组运行时脚本与数据契约接缝。目标是将“代码逻辑”与“资产填充”解耦，使后续每个角色、敌人、场景与音效工单只需新增注册表条目与资源文件。

## 接缝 1：普通与精英敌人的 `SpriteMetadataLoader` 接入

### 现状与断层

- `scripts/actors/enemy_profile.gd:33-55` 的 `EnemyProfile.FIELDS` 目前只包含 `modular_rig_meta`（面向巨型 Boss）以及纯色块占位字段（`body_size`、`body_color`、`outline_color`、`patch_*`）。
- `scripts/actors/enemy.gd:1265-1290` 的 `_apply_profile_visual()` 只处理两类分支：有 `modular_rig_meta` 时挂载 `ModularRigController`，否则操作 `Visual/Body` 等 `ColorRect` 节点。
- 仓库已存在按 `SpriteMetadataLoader` 格式落地的普通怪样本 `assets/sprites/enemies/regular_enemy/fern_beetle/fern_beetle_meta.json`（含 `body_sheet`、`frames`、`actions`），但 `enemy.gd` 尚未读取该类元数据。

### 目标数据形状与接口变更

1. **扩展 `EnemyProfile`**：
   - 在 `EnemyProfile.FIELDS` 增加可选字符串字段 `sprite_meta`（指向 `res://assets/sprites/enemies/.../*_meta.json`）。
   - 在 `EnemyProfile.validate()` 中校验：`sprite_meta` 必须为非空 `String`，且与 `modular_rig_meta` 互斥（防止同一敌人同时挂载两套渲染器）。
2. **扩展 `enemy.gd` 视觉装配与状态同步**：
   - `_apply_profile_visual()` 增加 `sprite_meta` 分支：调用 `SpriteMetadataLoader.load_character_sheet(sprite_meta_path)` 构建 `SpriteFrames`，挂载 `AnimatedSprite2D` 并应用 `pivot_offset`、`TEXTURE_FILTER_NEAREST` 与现有 `res://scripts/actors/enemy_visual.gdshader`（保持受击闪白 `flash`、预警 `telegraph`、死亡黑白淡出 `grayscale` 与 Boss/色块敌人完全一致）。
   - 隐藏占位 `ColorRect` 节点（`Body`、`Outline`、`Patch`、`EyeLeft`、`EyeRight`），保留独立的 `contact_box` / `hurtbox_rects` / `attack_box` 判定框解耦逻辑。
   - 新增 `_sync_sprite_animation()`，将敌人行为状态映射到标准动作名（`idle`、`move`、`windup`、`attack`、`hurt`），缺失某个可选动作时安全回落 `idle`。
3. **验证基准**：用现有 `fern_beetle_meta.json` 作为首个接入样本，在无头测试中验证加载、朝向翻转、Shader 参数生效与 `queue_free()` 零泄漏。

## 接缝 2：四可玩角色图集与皮肤加载解耦

### 现状与断层

- `scripts/actors/player.gd:204,532` 硬编码了单一路径常量 `CATGIRL_META_PATH := "res://assets/sprites/player/catgirl_96_meta.json"`，`enable_catgirl_sprite()` 只加载单套猫娘主体图集。
- `scripts/art/character_skin_catalog.gd:4-20` 的 `apply_skin()` 仅通过 `body.self_modulate` 给同一张猫娘贴图叠加纯色滤镜。
- `data/art_spec.json:106-160` 仅定义了单数键 `player_catgirl`，无法分别登记赫默（`hermo`）、莉娜（`lina`）、诺希斯（`gnosis`）与露米（`lumi`）四套正式 `96×96` 主体图集及异色皮肤。

### 目标数据形状与接口变更

1. **升级 `data/art_spec.json` 与 `CharacterSkinCatalog`**：
   - 将单数 `player_catgirl` 演进为 `playable_characters` 字典（按 `hermo`、`lina`、`gnosis`、`lumi` 索引），每项记录 `default` 与 `alternate`（或色板变体）对应的 `meta_json`、`body_sheet_png`，并明确四武器层 `weapon_sheet_png` 是共享单表还是按角色独立登记。
   - `CharacterSkinCatalog` 增加 `get_meta_path(character_id: String, skin_id: String) -> String`，在正式角色图集尚未全部到位期间允许未完成角色显式回落至过渡图集 + `self_modulate`，避免阻塞并行制作。
2. **泛化 `player.gd` 精灵装配**：
   - 将 `enable_catgirl_sprite()` 与内部 `_catgirl_*` 成员泛化为按 `(character_id, skin_id)` 加载/切换的方法（例如 `apply_character_visual(character_id, skin_id)`），在 `RunController`（`scripts/run/run_controller.gd:1269`）开局及切层进房时直接按 `_run_state.character_id` 与 `_run_state.skin_id` 装配。
   - `scripts/ui/settlement_view.gd:61` 与选人界面的头像读取同样改为从 `CharacterSkinCatalog` 获取对应角色贴图，消除对 `self_modulate` 染色假设的耦合。

## 接缝 3：房间 5 主题扩展与 `TileMapLayer` / 视差背景边界

### 现状与断层

- `scripts/rooms/room_theme.gd:16-19` 的 `IDS` 只有 `default`、`fantasy_beast`、`robot` 三个主题。
- `scripts/run/run_controller.gd:545-547` 的 `battle_theme_id()` 仅读取 `route.variant`，导致第 1 层（古生代生态）与第 3 层（跨时代古城）都落入 `default`，且第 2 层理性路线（L2B）的普通房（垂直森林实验室）与 Boss 房（粗野重工主机机房）无法区分。
- `scripts/rooms/room.gd:484-504` 的 `_apply_room_theme()` 目前仍给 `$Background`、`$Floor/Visual`、`$WallLeft/Visual`、`$WallRight/Visual`、`$Platform/Visual` 设置 `ColorRect.color` 并用 `ColorRect` 拼装 `$ThemeDecor`，`RoomTheme.load_tileset_texture()` 尚未接入真实战斗房间。

### 目标数据形状与接口变更

1. **扩展 `RoomTheme` 为 5 套明确主题 ID**：
   - `l1_ancient`（第 1 层：远古原生生态，兼容旧 `default` 回落）
   - `l2a_baroque`（第 2 层幻想变体：巴洛克幻想宫殿，映射 `fantasy_beast`）
   - `l2b_lab`（第 2 层理性变体普通/精英房：全封闭垂直森林高技派实验室，映射 `robot`）
   - `l2b_boss_industrial`（第 2 层理性变体 Boss 房：粗野重工主机机房，第四面墙反转）
   - `l3_ancient_city`（第 3 层：刚铎式跨时代古城）
2. **更新 `RunController.battle_theme_id()` 派发规则**：
   - 同时依据 `floor_index`、`entry.variant` 与 `entry.type == RouteGenerator.TYPE_BOSS` 决定最终主题 ID，不修改 `route_version=1` 与存档结构。
3. **在 `room.gd` 建立视觉替换层（严守碰撞零变更）**：
   - 保持 `Floor`、`WallLeft`、`WallRight`、`Platform` 的 `CollisionShape2D` 节点位置与尺寸完全不动。
   - 预留视觉挂载层：`ParallaxBackground`（或 2 层整数偏移远景节点）与 `TileMapLayer`（由 `room_tileset_32_meta.json` 按主题切换 `TileSetAtlasSource` 纹理），未配置正式瓦片的主题自动回退当前 `ColorRect` 渲染。

## 接缝 4：静态音频总线与运行时 `AudioManager`

### 现状与断层

- `project.godot` 未配置音频总线布局文件；`scripts/input/touch_settings.gd:111-117` 在运行时通过 `AudioServer.add_bus()` 临时创建 `Music` 与 `SFX` 总线。
- 全仓搜索 `AudioStream` 仅命中 `scripts/combat/room_combat.gd:1094` 的 1 处程序化波形蜂鸣器 `_cue_player`。
- `assets/audio/audio_manifest.json` 已经包含由 `bake_audio_sfx.py` 导出的结构化字段（`id`、`path`、`onset_s`、`peak_s`、`lufs`、`note` 等），但游戏中没有任何脚本读取该清单，也没有 BGM 播放器或 SFX 并发池。

### 目标数据形状与接口变更

1. **新增静态总线文件 `default_bus_layout.tres`**：
   - 在 `project.godot` 注册 `[audio] buses/default_bus_layout="res://default_bus_layout.tres"`，固定 `Master`、`Music`、`SFX` 三条总线，避免依赖设置界面打开顺序才创建总线。
   - `touch_settings.gd` 保留 `linear_to_db(maxf(value, 0.0001))`（严格遵守 Godot 4.3 护栏，禁用 `volume_linear`），仅读写既有总线索引。
2. **新增极简运行时 `AudioManager`（Autoload 或挂于 `RunController`）**：
   - 启动时加载 `res://assets/audio/audio_manifest.json`，按 `id`（以及 `pitch_scale` 音符键，如 `pickup_coin_scale` + `C5`）建立路径与 `onset_s` 索引，支持延迟加载或按分类缓存 `AudioStream`。
   - **BGM 通道**：提供 `play_bgm(track_id: String, fade_sec: float = 0.4)` 与 `stop_bgm(fade_sec: float = 0.4)`，管理双 `AudioStreamPlayer`（总线 `Music`）交叉淡入淡出，并响应 `MetaSaveStore` 的 `selected_bgm`（节点 24 主界面切歌）与楼层/Boss 房切换。
   - **SFX 通道**：维护固定大小的 `AudioStreamPlayer` 池（总线 `SFX`，例如 8 通道，防止连击或弹幕同时爆音），提供 `play_sfx(sfx_id: String, options := {})`，支持五声音阶连续拾取升调索引与同 ID 最小重触发冷却（例如 40 ms 防相位叠加）。
   - **无头安全**：在 `--headless` 测试环境下保持零报错、不阻塞退出、不产生 `ObjectDB` 泄漏（退出前显式停止并释放动态节点）。

## 接缝验收清单（T0 完成判定）

- 所有 4 组接缝均以已有样本（`fern_beetle_meta.json`、猫娘图集、`room_tileset_32_meta.json`、现有 3 条 WAV 与 `audio_manifest.json`）在 `scripts/run_tests.ps1` 下通过新增单测。
- 现有全部阶段 1 至 6 回归测试与 `run_flow_smoke.tscn` 保持全绿。
- 房间碰撞体、存档版本（`schema_version` / `route_version`）与双端触屏坐标零破坏变更。
