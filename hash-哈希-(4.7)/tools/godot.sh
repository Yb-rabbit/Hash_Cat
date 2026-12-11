#!/usr/bin/env bash
# 通用 Godot 启动器（Linux / macOS）—— 自己找 Godot、自己定位工程根，参数原样透传。
#
#   ./tools/godot.sh --headless --script res://tests/test_rules.gd
#   ./tools/godot.sh res://scenes/Main.tscn -- --endless
#   ./tools/godot.sh --script res://tools/shot_house3d.gd -- --shot=shots/over.png --when=over
#
# 查找顺序：$GODOT_PATH → $GODOT4_PATH → $GODOT_EXE
#          → PATH 里的 godot4 / godot → 常见安装路径（含 macOS 的 Godot.app）
# 换版本：export GODOT_PATH=/path/to/godot
# 调用方传的 --path 一律被剔掉，统一落在工程根（有 project.godot 的那层）。
set -euo pipefail

## tools/ 的上一层就是工程根 —— 文档里从此不用写 cd。
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)

find_godot() {
  local k v n p
  for k in GODOT_PATH GODOT4_PATH GODOT_EXE; do
    eval "v=\${$k:-}"
    if [ -n "${v:-}" ] && [ -x "$v" ]; then printf '%s\n' "$v"; return 0; fi
  done
  for n in godot4 godot godot.x11.opt.tools.64; do
    if command -v "$n" >/dev/null 2>&1; then command -v "$n"; return 0; fi
  done
  for p in /usr/bin/godot /usr/local/bin/godot /opt/godot/godot \
           /Applications/Godot.app/Contents/MacOS/Godot; do
    if [ -x "$p" ]; then printf '%s\n' "$p"; return 0; fi
  done
  return 1
}

if ! exe=$(find_godot); then
  printf '找不到 Godot 可执行文件。任选一种：\n' >&2
  printf '  1) export GODOT_PATH=/path/to/godot\n' >&2
  printf '  2) 把 godot 加进 PATH（命令名叫 godot 或 godot4）\n' >&2
  exit 1
fi

## 剔掉调用方传的 --path（两边各写一次会打架），其余原样透传（含 -- 之后的 user args）。
pass=()
while [ $# -gt 0 ]; do
  case "$1" in
    --path)   shift; if [ $# -gt 0 ]; then shift; fi ;;
    --path=*) shift ;;
    *)        pass+=("$1"); shift ;;
  esac
done

if [ -n "${GODOT_LAUNCHER_VERBOSE:-}" ]; then
  printf '[godot] %s\n[godot] root=%s\n' "$exe" "$root" >&2
fi

exec "$exe" --path "$root" ${pass[@]+"${pass[@]}"}
