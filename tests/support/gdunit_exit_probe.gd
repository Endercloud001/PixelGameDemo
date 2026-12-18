extends SceneTree

## 独立进程复现 gdUnit4 4.3.1 的退出残留，不加载游戏、套件或 CLI。
func _initialize() -> void:
	var signals := GdUnitSignals.instance()
	var id := signals.get_instance_id()
	signals = null
	print("singleton_id=", id, " meta_before=", Engine.has_meta(GdUnitSignals.META_KEY))
	if "--control" in OS.get_cmdline_user_args():
		# 对照组只有 Engine 元数据持有实例，没有信号连接。
		Engine.remove_meta(GdUnitSignals.META_KEY)
	else:
		GdUnitSignals.dispose()
	print("meta_after=", Engine.has_meta(GdUnitSignals.META_KEY),
			" instance_exists=", is_instance_id_valid(id))
	quit()
