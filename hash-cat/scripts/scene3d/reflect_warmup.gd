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

## ⚠️ 同类的「渲染器不支持」清单 —— 2026-12 排查「道具在桌上漂浮」时确认的，
##    别再回 HOUSE3D.tscn 里调这几行，调了不会有任何反应：
##
##    · SSR   ：Compatibility 没有。引擎启动直接报
##              "Screen-space reflections (SSR) are only available when using
##               the Forward+ renderer."
##    · SSAO  ：Compatibility 也没有。ssao_enabled / ssao_radius / ssao_intensity
##              三项被**静默忽略**（连警告都没有，所以特别容易误导人）。
##
##    后果：桌面和道具之间**没有任何接触暗部**，只剩聚光灯投的方向阴影。凡是靠
##    阴影「贴地」的东西都会显得浮着 —— 道具原本悬在桌面上方 2 mm
##    （house_cards.gd 的 lift），那条亮缝就是这么来的，看着像悬浮。
##    补偿办法也写在 house_cards.gd：sink（沉进桌面 1.5 mm，让几何体的相交边界
##    代替 SSAO 那一圈暗部）。
##
##    真要开这两项得把 project.godot 的 rendering_method 改成 forward_plus，
##    但全场亮度会整体变一档（glow 散光 + SSAO 压暗 + SSR 都活过来），
##    灯排 energy_lit / 弹药盒 emission / tonemap_exposure 全部要重新调。
##    **别为了一个缝去动它。**
##
##    HOUSE3D.tscn 里这几行旁边也有同样的说明，但 Godot 编辑器一保存 .tscn
##    就会把手写注释整个丢掉（ResourceSaver 按内存重序列化，不保留原文）——
##    所以真正的「永久版」在这里，别只依赖那份。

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
