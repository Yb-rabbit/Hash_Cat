extends ReflectionProbe
## 房间反射探针的「先连拍十几帧、再锁定」补丁。挂到任何 ReflectionProbe 上就行。
##
## 为什么必须补这一下：探针用 UPDATE_ONCE 时是在**第一个渲染帧**就把 cubemap 拍掉，
## 而那一帧 WorldEnvironment / glb 材质 / 灯还没全部进渲染器 —— 拍到的是一张
## 近乎全黑的图，之后永久锁死、再也不更新。实测（0-255 感知亮度）：
##   · 黑 cubemap：弹药盒金属反射 13.1，和把探针删掉一模一样 —— 一分钱没给
##   · 正常 cubemap：HOUSE3D 上墙 41.5 → 51.9、墙裙 51.2 → 58.8（盒子里的金属真拿到反射）
##
## 所以：先 UPDATE_ALWAYS 连拍，等画面稳定再切回 UPDATE_ONCE（之后零开销）。
## 灯是静态的、墙面不会动，拍一次就够用到退出。
##
## ⚠️ 另有一条不归这个脚本管、但必须记住的：interior 要保持 true。
## 设成 false 时探针会变成「全场反射源」，把整屋按房间自己的暗 cubemap 重算 ——
## 桌面 116 → 44、墙裙 124 → 61、上墙 103 → 55（看起来像灯全灭了），
## 而且和拍得准不准无关（黑图 / 正常图都是这个数）。

## 连拍多少帧。12 帧 ≈ 0.2 s（60 fps），肉眼看不见；
## 抓图工具默认等 0.35 s 才截，来得及。
@export var warmup_frames: int = 12


func _ready() -> void:
	update_mode = ReflectionProbe.UPDATE_ALWAYS
	_warmup()


func _warmup() -> void:
	for i in warmup_frames:
		await get_tree().process_frame
	if is_inside_tree():
		update_mode = ReflectionProbe.UPDATE_ONCE
