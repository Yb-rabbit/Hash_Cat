extends SceneTree
## 通用 GLB 校验：切块、结构计数、MAT_CanAlu 值、12 张图是否还在

const CUR := "res://assets/hotpot/HashCat_Hotpot_v7fix.glb"
const REF := "res://assets/hotpot/HashCat_Hotpot_v7_merged.glb"

func _u32(a: PackedByteArray, o: int) -> int:
	return a.decode_u32(o)

func _chunks(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	var raw := f.get_buffer(f.get_length())
	f.close()
	var d := {"raw": raw, "json": null, "bin": null, "json_off": -1, "bin_off": -1}
	var off := 12
	while off < raw.size():
		var cl := _u32(raw, off)
		var ct := _u32(raw, off + 4)
		if ct == 0x4E4F534A:
			d["json"] = raw.slice(off + 8, off + 8 + cl)
			d["json_off"] = off + 8
		elif ct == 0x004E4942:
			d["bin"] = raw.slice(off + 8, off + 8 + cl)
			d["bin_off"] = off
		off += 8 + cl
	return d

func _init() -> void:
	var c: Dictionary = _chunks(CUR)
	var raw: PackedByteArray = c["raw"]
	print("[%s] %d bytes" % [CUR.get_file(), raw.size()])
	print("  magic=0x%08X ver=%d" % [_u32(raw, 0), _u32(raw, 4)])
	print("  total_declared=%d actual=%d ok=%s" % [_u32(raw, 8), raw.size(), str(_u32(raw, 8) == raw.size())])
	print("  json_len=%d bin_len=%d" % [c["json"].size(), c["bin"].size()])

	var j: Dictionary = JSON.parse_string(c["json"].get_string_from_utf8())
	if j == null:
		print("  !! JSON parse FAILED")
		quit(1)
		return
	print("  nodes=%d meshes=%d materials=%d images=%d cameras=%d anims=%d textures=%d" % [
		j["nodes"].size(), j["meshes"].size(), j["materials"].size(), j["images"].size(),
		j["cameras"].size(), j["animations"].size(), j["textures"].size()])
	print("  cameras: ", str(j["cameras"].map(func(x): return x.get("name"))))
	print("  anims: ", str(j["animations"].map(func(x): return x.get("name"))))

	for m in j["materials"]:
		if m["name"] == "MAT_CanAlu":
			print("  MAT_CanAlu = ", JSON.stringify(m))

	print("  images: ", str(j["images"].map(func(x): return x.get("name"))))

	# 与参考版对比 BIN / 结构
	var r: Dictionary = _chunks(REF)
	print("\n[ref] %s  json_len=%d bin_len=%d" % [REF.get_file(), r["json"].size(), r["bin"].size()])
	print("  BIN identical to ref: ", str(c["bin"] == r["bin"]))

	var rj: Dictionary = JSON.parse_string(r["json"].get_string_from_utf8())
	for k in ["nodes", "meshes", "materials", "images", "cameras", "animations"]:
		print("  %-11s cur=%d ref=%d" % [k, j[k].size(), rj[k].size()])

	# 材质参数差异（相对参考版）
	print("\n  material pbr diffs vs ref:")
	var n := 0
	for i in j["materials"].size():
		var a: Dictionary = j["materials"][i].get("pbrMetallicRoughness", {})
		var b: Dictionary = rj["materials"][i].get("pbrMetallicRoughness", {})
		for k in ["metallicFactor", "roughnessFactor", "baseColorFactor"]:
			var va = a.get(k, 1.0)
			var vb = b.get(k, 1.0)
			if str(va) != str(vb):
				print("    %-18s %-16s %s -> %s" % [j["materials"][i]["name"], k, str(vb), str(va)])
				n += 1
	print("    total %d" % n)
	quit(0)
