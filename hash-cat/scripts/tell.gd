class_name Tell
extends RefCounted
## 读破绽系统：意图 → 表情 key → 文案。
## 诈术 = 表情给出与真实意图相反的那一类。

## 真实意图对应的「诚实演出」表情
const CORRECT := {
	"attack": "alert",      # 下一发实弹，欲攻击 → 攻击前摇
	"waste": "cold",        # 知道是虚弹 → 敷衍嘴硬
	"item": "tsundere",     # 使用道具 → 别扭 / 舍不得
	"fake": "pretend",      # 假装残血骗判断 → 若无其事
}

## 诈术时替换成的表情
const BETRAY := {
	"attack": "pretend",
	"waste": "edge",
	"item": "cold",
	"fake": "alert",
}

const LINES := {
	"cold": [
		"它舔了舔爪子，动作慢了半拍。",
		"「哦。」它连眼皮都没抬。",
		"它盯着墙，好像在数墙上的霉点。",
		"尾巴随意扫了两下，敷衍得很有诚意。",
	],
	"pretend": [
		"它装作若无其事地舔了三下毛。",
		"它打了个哈欠，把牙收得干干净净。",
		"它慢悠悠地伸了个懒腰，像刚睡醒。",
		"它歪头看你，眼睛圆得不太自然。",
	],
	"alert": [
		"屁股压低了半寸，尾巴尖在抖。",
		"耳朵向前一倾，瞳孔缩成一条线。",
		"它的爪子扣住桌面，指甲露出来一点点。",
		"它不眨眼了。",
	],
	"tsundere": [
		"它低头闻了闻猫薄荷……又迅速移开视线。",
		"「这不是给你看的。」它挪开了半个身位。",
		"它把纸箱往自己这边扒了扒。",
		"耳朵塌了一边，假装在整理胡须。",
	],
	"edge": [
		"它安静得过分。",
		"喉咙里滚出一声很低的呼噜。",
		"尾巴整根僵住，像一根被拉直的绳。",
		"它舔了一下上唇，又舔了一下。",
	],
}

## 生成一次演出。返回 {text, emotion, betrayed}
static func decide(intent: String, hp: int, rng: RandomNumberGenerator) -> Dictionary:
	var rate: float = Rules.BETRAY_RATE.get(hp, 0.2)
	var betrayed := rng.randf() < rate
	var emotion: String = BETRAY.get(intent, "cold") if betrayed else CORRECT.get(intent, "cold")
	return {
		"text": pick_line(emotion, rng),
		"emotion": emotion,
		"betrayed": betrayed,
	}

static func pick_line(emotion: String, rng: RandomNumberGenerator) -> String:
	var pool: Array = LINES.get(emotion, LINES["cold"])
	return pool[rng.randi_range(0, pool.size() - 1)]

static func correct_emotion(intent: String) -> String:
	return CORRECT.get(intent, "cold")

static func betray_emotion(intent: String) -> String:
	return BETRAY.get(intent, "cold")
