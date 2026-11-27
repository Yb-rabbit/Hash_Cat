extends SceneTree
## 3D 灰盒结构自检：godot --headless --path . --script res://tests/test_scene3d.gd
## 退出码 0 = 全部通过。

var fails := 0
var checks := 0

func _initialize() -> void:
	_run()

func _run() -> void:
	print("== 恶猫转盘 · 3D 灰盒自检 ==")
	var packed := load("res://scenes/Table3D.tscn") as PackedScene
	_check(packed != null, "场景可加载")
	if packed == null:
		_finish()
		return

	var d = packed.instantiate()
	get_root().add_child(d)
	await process_frame

	# ---------------- 环境
	var env: Environment = d.env
	_check(env != null and env.glow_enabled, "Glow 开启（锅/灯笼发光靠它）")
	_check(env.fog_enabled, "雾开启")
	_check(env.fog_mode == Environment.FOG_MODE_EXPONENTIAL, "指数雾")
	_check(env.background_color.b > env.background_color.r, "夜色偏蓝")

	# ---------------- 尺度 / 构图（机位由 CameraRig 定死）
	var cam: Camera3D = d.player_cam
	_check(d.camera_rig != null, "镜头导演已挂载")
	_check(cam.position.distance_to(CameraRig.BASE_POS) < 0.01, "机位 = CameraRig.BASE_POS（含呼吸位移容差）")
	_check(is_equal_approx(cam.fov, CameraRig.BASE_FOV), "FOV = 62（整条托盘 + 猫头能同时收进画面，格子不被裁）")
	_check(absf(cam.rotation_degrees.x - CameraRig.BASE_PITCH) < 0.5, "下俯 27°")
	_check(absf(cam.rotation_degrees.y - CameraRig.BASE_YAW) < 0.5, "机位不对准正中心（偏轴构图）")
	_check(cam.position.x < -0.02, "相机偏左一点：托盘形成斜向引导线")

	var table = d.get_node("TableTop")
	var top_mesh := table.mesh as CylinderMesh
	_check(is_equal_approx(top_mesh.top_radius, 0.80), "桌面半径 0.8")
	_check(is_equal_approx(table.position.y + top_mesh.height * 0.5, 0.75), "桌面高度 0.75")

	# ---------------- 静态托盘（不再有转盘）
	_check(d.get_node_or_null("Turntable") == null, "转盘已撤掉")
	_check(d.get_node_or_null("Tray") != null, "托板在桌上")
	_check(d.tray.slots.size() == 8, "托盘 8 个凹位（6 盘 + 2 只加菜扣碗）")
	_check(is_equal_approx(d.tray.slot_local(0).z, Tray3D.ROW_NEAR_Z), "0 号位在托盘上")
	_check(d.tray.slot_local(1).x > d.tray.slot_local(0).x, "队列读法：从左到右")
	_check(d.tray.slot_local(7).x - d.tray.slot_local(0).x > 1.1, "8 格一字排开")
	_check(d.tray.now_ring != null and d.tray.now_ring.visible, "「现在这一盘」金环可见")

	var pot = d.get_node("Pot")
	_check(is_equal_approx((pot.mesh as CylinderMesh).top_radius, 0.25), "锅半径 0.25")

	var soup = d.get_node("Soup")
	_check((soup.material_override as StandardMaterial3D).emission_enabled, "汤面自发光")

	# ---------------- 猫
	var cat = d.cat
	_check(cat != null, "猫存在")
	_check(is_equal_approx(cat.world_head_height(), 1.08), "猫头高度 1.08")
	_check(cat.ear_l != null and cat.ear_r != null, "双耳存在")
	_check(cat.tail_pivot.get_child_count() >= 3, "尾巴分节")
	_check(absf(cat.head_pivot.rotation.y) <= deg_to_rad(31.0), "猫头视线限位")

	var ear_before: float = cat.ear_l.rotation.x
	cat.set_emotion("edge", true)
	_check(absf(cat.ear_l.rotation.x - ear_before) > 0.5, "压耳表情生效")
	_check(cat.scale.x > 1.0, "炸毛缩放生效")
	cat.set_emotion("cold", true)
	var cold_ear: float = cat.ear_l.rotation.x
	cat.set_emotion("tsundere", true)
	_check(cat.ear_l.rotation.x > cold_ear + 0.4, "傲娇表情：单耳压平")
	cat.set_emotion("cold", true)

	# ---------------- 盘子 / 空盘
	_check(d.plates.size() == 8, "托盘上 8 个盘位（6 盘 + 2 只加菜扣碗）")
	var same_mat := true
	for p in d.plates:
		if p.get_node("Dish").material_override != d.plate_material:
			same_mat = false
	_check(same_mat, "揭晓前所有盘子共用同一材质")
	_check(is_equal_approx((d.plates[0].get_node("Dish").mesh as CylinderMesh).top_radius, 0.085), "盘子尺寸一致")

	_check(d.stacks.size() == 2, "两叠空盘（你 / 猫各一叠）")
	var c0: int = d.stacks[0].count
	d.stacks[0].add_empty_plate()
	_check(d.stacks[0].count == c0 + 1, "空盘可叠、可数")
	d.stacks[0].pop_empty_plate()
	_check(d.stacks[0].count == c0, "回锅只撤最上面一只")

	# ---------------- 桌上公开账本（无文字的实物）
	_check(d.props != null, "账本实体已摆上桌")
	_check(d.props.jars.size() == 2, "加菜罐两只")
	_check(d.props.spicy_sticks.size() == 6 and d.props.water_sticks.size() == 6, "辣 / 水签各一把")
	_check(d.props.heat_beads[0].size() == 4 and d.props.heat_beads[1].size() == 4, "两边各有 4 格上火")

	# ---------------- 灯光三态 + 焦点
	d.set_mood("default", true)
	var main_e: float = d.main_light.light_energy
	var fog0: float = env.fog_density
	_check(is_equal_approx(main_e, 0.62), "默认主光 0.62（侧上方打，不是平光）")
	_check(env.ambient_light_energy < 0.1, "环境光压到 0.06：暗部留得住")
	_check(d.main_light.position.x < -0.3 and d.main_light.position.z > 0.3, "主光在你这一侧斜上方")
	_check(d.cat_light.position.z < -1.2, "冷光在猫身后：脸只吃锅内暖光（鬼光）")

	d.set_mood("debt", true)
	_check(d.main_light.light_energy < main_e, "疯批：主光压暗")
	_check(env.fog_density > fog0, "疯批：雾变浓")
	_check(d.pot_light.light_color.g > d.pot_light.light_color.r, "疯批：锅内光转绿")
	_check(d.cat_light.light_energy > 1.5, "疯批：顶光直射")
	_check(d.cat.emotion == "edge", "疯批：猫表情切 edge")
	_check(d.lantern_lights[0].light_energy < 0.1, "疯批：灯笼几乎熄灭")
	_check(d.soup_material.emission.g > d.soup_material.emission.r, "疯批：汤底转绿")

	d.set_mood("sweet", true)
	_check(env.fog_density < fog0, "乖巧：雾变薄")
	_check(d.cat_light.light_energy > 0.6, "乖巧：猫侧暖光")
	_check(d.soup_material.emission.r > d.soup_material.emission.g, "乖巧：汤底回暖")
	_check(d.main_light.light_energy > main_e, "乖巧：暖光更亮")

	d.set_mood("focus", true)
	_check(d.main_light.light_energy < 0.1, "焦点态：关掉主光只剩锅光")
	_check(d.neon_label.modulate.a < 0.05, "焦点态：霓虹熄灭")
	_check(d.lantern_material.emission_energy_multiplier < 0.05, "焦点态：灯笼熄灭")
	_check(d.card_labels[0].modulate.a < 0.2, "焦点态：卡牌文字压暗")
	d.set_mood("default", true)
	_check(is_equal_approx(d.main_light.light_energy, 0.62), "默认可恢复")

	# ---------------- 镜头导演：主视角 / 注意力 / 特写
	d.camera_rig.enabled = true
	d.camera_rig.insert("slot")
	_check(d.camera_rig.is_inserted(), "特写可插入（当前盘）")
	_check(cam.fov < 45.0, "特写收窄焦段")
	d.camera_rig.base()
	_check(not d.camera_rig.is_inserted(), "base() 收回主视角")
	_check(cam.position.distance_to(CameraRig.BASE_POS) < 0.01, "收回后机位回到主视角")
	_check(d.tray.attention != null and d.tray.attention.visible, "当前盘头顶那束光在")
	var x0: float = d.tray.attention.position.x
	d.tray.set_current(4)
	await create_timer(0.4).timeout
	_check(absf(d.tray.attention.position.x - d.tray.slot_local(4).x) < 0.01, "换盘时那束光跟着金环走")
	_check(absf(d.tray.attention.position.x - x0) > 0.3, "确实挪了位置")
	d.tray.set_current(0)

	# ---------------- 账本事件链路
	var got := [""]
	d.account_recorded.connect(func(key: String) -> void: got[0] = key)
	d.on_account_recorded("debt")
	_check(got[0] == "debt", "记账事件 -> 灯光切换链路")
	_check(d.mood.current == "debt", "事件后进入疯批态")
	d.set_mood("default", true)

	# ---------------- 揭晓 / 蒸汽 / 霓虹 / 相机
	d.reveal_plate(0, true)
	var dish = d.plates[0].get_node("Dish")
	_check(dish.material_override != d.plate_material, "辣菜揭晓：盘子换发光材质")
	_check(d.get_node_or_null("RevealPuff") != null, "辣菜揭晓：生成红烟粒子")
	d.reveal_plate(1, false)
	_check(d.plates[1].get_node("Dish").material_override != d.plate_material, "水菜揭晓：平静换色")

	_check(d.steam.size() == 2, "蒸汽两束")
	_check(d.steam[0].emitting, "蒸汽默认在冒")
	_check(d.neon_label.text == "辣", "霓虹招牌写「辣」")
	_check(d.get_node_or_null("Ledger") != null, "账本在桌上")
	_check(d.get_node_or_null("Brush") != null, "毛笔在桌上")

	d.set_turn(1)
	_check(d.tray.act_lamp.position.z < 0.0, "AI 回合：灯挪到猫那一侧")
	d.set_turn(0)
	_check(d.tray.act_lamp.position.z > 0.0, "玩家回合：灯回到托盘前沿")

	d.show_cat_closeup()
	_check(d.cat_cam.current, "猫特写相机可切")
	d.show_player_view()
	_check(d.player_cam.current, "可回第一人称")

	d.queue_free()
	await process_frame
	_finish()

# ---------------------------------------------------------------- 断言

func _check(cond: bool, label: String) -> void:
	checks += 1
	if cond:
		print("  PASS  " + label)
	else:
		fails += 1
		printerr("  FAIL  " + label)

func _finish() -> void:
	print("--------------------------------")
	print("检查 %d 项，失败 %d 项" % [checks, fails])
	quit(0 if fails == 0 else 1)

