extends SceneTree
## 生成内置 11 张道具的 .tres（唯一源数据在本文件的 BUILTIN 表里）。
## 用法：godot --headless --path . --script res://tools/make_cards.gd
## 改完表重跑即可；新增道具可以在这里加一行，也可以直接往 data/cards 放 .tres。

const DIR := "res://data/cards"

const BUILTIN := [
	{
		"id": "chili", "label": "辣椒", "category": "season", "target": "plate",
		"effects": [{"op": "set_content", "content": "spicy"}],
		"anim": "chili", "note": "盖着加辣：这盘必辣，封条公开、内容私知",
	},
	{
		"id": "water", "label": "冰水", "category": "season", "target": "plate",
		"effects": [{"op": "set_content", "content": "water"}],
		"anim": "water", "note": "盖着加水：这盘必水，可配合自己吃白赚回合",
	},
	{
		"id": "extra", "label": "加菜", "category": "season", "target": "tail",
		"effects": [{"op": "insert_plate", "source": "new"}],
		"anim": "extra", "note": "从锅后双罐取一份扣碗：本局罐里固定 1 辣 1 水，最多加 2 次",
	},
	{
		"id": "mustard", "label": "芥末", "category": "season", "target": "plate",
		"effects": [{"op": "mark_seasoned"}],
		"anim": "mustard", "note": "只贴封条不改结果：纯诈唬，专治看条推理",
	},
	{
		"id": "recycle", "label": "回锅", "category": "season", "target": "tail",
		"effects": [{"op": "insert_plate", "source": "eaten"}],
		"anim": "recycle", "note": "挑一张已吃盘放回队尾：辣/水对双方公开，数量守恒",
	},
	{
		"id": "peek", "label": "掀盖", "category": "info", "target": "plate",
		"effects": [{"op": "reveal_base"}],
		"anim": "peek", "note": "只自己看到底料；和加料组合成必保送回合",
	},
	{
		"id": "discard", "label": "撤盘", "category": "interfere", "target": "plate",
		"effects": [{"op": "discard_plate"}, {"op": "ledger", "kind": "grudge", "n": 1}],
		"anim": "discard", "note": "公开揭晓并移走当前盘，不结算上火",
	},
	{
		"id": "lock", "label": "锁喉", "category": "interfere", "target": "opponent",
		"effects": [{"op": "skip_turn"}, {"op": "ledger", "kind": "grudge", "n": 2}],
		"anim": "lock", "note": "对方下一次投喂跳过；不叠加",
	},
	{
		"id": "swap", "label": "调包", "category": "interfere", "target": "plate",
		"effects": [{"op": "swap_order"}],
		"anim": "swap", "note": "当前盘与下一盘换位，打乱节奏",
	},
	{
		"id": "milk", "label": "冰奶", "category": "body", "target": "self",
		"effects": [{"op": "heat", "who": "self", "delta": -1}],
		"anim": "milk", "note": "自己上火 −1；满格不能用",
	},
	{
		"id": "feed_milk", "label": "喂奶", "category": "body", "target": "opponent",
		"effects": [
			{"op": "heat", "who": "opponent", "delta": -1},
			{"op": "ledger", "kind": "favor", "n": 3},
		],
		"anim": "feed_milk", "note": "帮它降火换 +3 恩：短期资敌，长期养乖",
	},
]

func _initialize() -> void:
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR)) != OK:
		printerr("无法创建目录：" + DIR)
		quit(1)
		return

	var saved := 0
	for row in BUILTIN:
		var spec := CardSpec.new()
		spec.id = str(row["id"])
		spec.label = str(row["label"])
		spec.category = str(row["category"])
		spec.targets = [str(row["target"])]
		spec.effects = row["effects"]
		spec.anim_key = str(row.get("anim", ""))
		spec.max_per_turn = int(row.get("max_per_turn", 1))
		spec.public_act = bool(row.get("public_act", true))
		spec.note = str(row.get("note", ""))
		var path := DIR.path_join(spec.id + ".tres")
		var err := ResourceSaver.save(spec, path)
		if err != OK:
			printerr("保存失败 %s（错误码 %d）" % [path, err])
			quit(1)
			return
		saved += 1
	print("已生成 %d 张道具 → %s" % [saved, DIR])
	quit(0)
