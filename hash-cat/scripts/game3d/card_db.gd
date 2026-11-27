class_name CardDB
extends RefCounted
## 道具注册表：唯一的公开扩展入口。
##   CardDB.register(spec)                         ## 代码里加一张
##   CardDB.load_all()                             ## 自动扫描 res://data/cards/*.tres
##   CardDB.get_card(id) / ids() / all() / can_apply(id, target)
## 新增道具不需要改状态机；只有想加全新「效果」时才动 effects.gd + battle3d.gd。

const DIR := "res://data/cards"

const CAT_SEASON := "season"
const CAT_INFO := "info"
const CAT_INTERFERE := "interfere"
const CAT_BODY := "body"

## 手牌上限与抽牌规则也在数据层，方便后续调参（战斗层直接引用）。
const HAND_MAX := 2

static var _cards: Dictionary = {}
static var _loaded := false

static func reset() -> void:
	_cards.clear()
	_loaded = false

static func register(spec: CardSpec) -> bool:
	if spec == null or spec.id.is_empty():
		return false
	if spec.label.length() > 4:
		push_warning("道具 %s 的牌面文字超过 4 字，会被截断" % spec.id)
	_cards[spec.id] = spec
	return true

## 扫描 data/cards 下所有 .tres；重复调用安全（force 才会重扫）。
static func load_all(force := false) -> int:
	if _loaded and not force:
		return _cards.size()
	_cards.clear()
	var dir := DirAccess.open(DIR)
	if dir != null:
		for file_name in dir.get_files():
			if not file_name.ends_with(".tres"):
				continue
			var res: Resource = ResourceLoader.load(DIR.path_join(file_name))
			if res is CardSpec:
				register(res)
	_loaded = true
	return _cards.size()

static func get_card(id: String) -> CardSpec:
	load_all()
	return _cards.get(id, null)

static func has_card(id: String) -> bool:
	return get_card(id) != null

## 排序保证抽牌与测试可复现。
static func ids() -> Array:
	load_all()
	var out: Array = _cards.keys()
	out.sort()
	return out

static func all() -> Array:
	load_all()
	var out: Array = []
	for id in ids():
		out.append(_cards[id])
	return out

static func by_category(category: String) -> Array:
	var out: Array = []
	for spec in all():
		if spec.category == category:
			out.append(spec)
	return out

## 静态校验（不碰战斗状态）：卡存在、目标合法、算子认识。
## 战斗内的校验（手上有没有、这盘封没封条）在 Battle3D.can_apply。
static func can_apply(id: String, target_kind: String) -> Dictionary:
	var spec := get_card(id)
	if spec == null:
		return {"ok": false, "reason": "没有这张牌"}
	if not spec.has_target(target_kind):
		return {"ok": false, "reason": "目标不对"}
	if spec.effects.is_empty():
		return {"ok": false, "reason": "这张牌没有效果"}
	for op in spec.ops():
		if not Effects.OP_NAMES.has(op):
			return {"ok": false, "reason": "未知效果 %s" % op}
	return {"ok": true, "reason": ""}
