#!/bin/bash
# HuaGuDuo 版本隔离修复轮门禁（从 m6fix-handoff/runner/gates.sh 沿用 12 组, 本轮改 2 处 + 新增 1 组）：
#   · 第 8 组（Node 静态 API）：事实库缺失时必须是显式 N/A-未构建（退出码 3），
#     不再用 shell 的 if 直接跳过、也不许打印"通过"；
#   · 第 12 组（新增）：版本隔离 A01/A03/A04/A06 断言与负向对照。
#   · 第 14 组（2027-01-02 新增）：纯色贴图字面量门禁（实机纯绿面板回归）+ 负向对照。
# 用法: gates.sh <输出目录> [仓库根]
set -u
OUT=${1:?输出目录}
ROOT=${2:-.}
LUA=/home/trae/m5-tools/lua
BASE_TICKS=/home/trae/huaguduo-m3-handoff/verification
mkdir -p "$OUT"
cd "$ROOT" || exit 2
rc_all=0
na_count=0

echo "== 0) 多 TOC 校验 ==" | tee "$OUT/toc.txt"
python3 tools/check_toc.py 2>&1 | tee -a "$OUT/toc.txt"
[ "${PIPESTATUS[0]}" -eq 0 ] || rc_all=1

echo "== 1) Lua 语法 ==" | tee "$OUT/syntax.txt"
python3 /home/trae/m5-tools/syntax_check.py "$ROOT" 2>&1 | tee -a "$OUT/syntax.txt"
[ "${PIPESTATUS[0]}" -eq 0 ] || rc_all=1

echo "== 2) flavor 层级纪律（直调 API 已升 error）==" | tee "$OUT/discipline.txt"
node tools/check_flavor_discipline.js 2>&1 | tee -a "$OUT/discipline.txt"
[ "${PIPESTATUS[0]}" -eq 0 ] || rc_all=1
node tools/check_flavor_discipline.js --core-zero 2>&1 | tee -a "$OUT/discipline-corezero.txt" >/dev/null
[ "${PIPESTATUS[0]}" -eq 0 ] || { echo "  core-zero 失败" | tee -a "$OUT/discipline.txt"; rc_all=1; }

echo "== 3) 兼容冒烟四档 ==" | tee "$OUT/smoke.txt"
for p in titan mop tbc vanilla; do
  COMPAT_PROFILE=$p $LUA tools/compat_smoke.lua > "$OUT/smoke-$p.txt" 2>&1
  rc=$?
  echo "  $p exit=$rc $(tail -1 "$OUT/smoke-$p.txt")" | tee -a "$OUT/smoke.txt"
  [ $rc -eq 0 ] || rc_all=1
done

echo "== 4) 核心层逐拍 ==" | tee "$OUT/core.txt"
mkdir -p /tmp/hgd-baseline
git show m0-baseline-main:Engine.lua    > /tmp/hgd-baseline/Engine.lua 2>/dev/null
git show m0-baseline-main:AuraQuery.lua > /tmp/hgd-baseline/AuraQuery.lua 2>/dev/null
HGD_BASE=/tmp/hgd-baseline ENGINE_IMPL=baseline COMPAT_PROFILE=titan $LUA tools/core_ticks.lua > "$OUT/core-base.txt" 2>&1
ENGINE_IMPL=unified COMPAT_PROFILE=titan $LUA tools/core_ticks.lua > "$OUT/core-new.txt" 2>&1
if diff -q <(tail -n +2 "$OUT/core-base.txt") <(tail -n +2 "$OUT/core-new.txt") >/dev/null; then
  echo "  titan 核心层 diff=0（第 1 行 impl= 标记不计）" | tee -a "$OUT/core.txt"
else
  echo "  titan 核心层 DIFF != 0" | tee -a "$OUT/core.txt"; rc_all=1
fi
tail -n +2 "$OUT/core-base.txt" > "$OUT/core-base-body.txt"
tail -n +2 "$OUT/core-new.txt" > "$OUT/core-new-body.txt"
for p in mop tbc vanilla; do
  ENGINE_IMPL=unified COMPAT_PROFILE=$p $LUA tools/core_ticks.lua > "$OUT/core-$p.txt" 2>&1
  rc=$?
  echo "  $p exit=$rc $(tail -1 "$OUT/core-$p.txt")" | tee -a "$OUT/core.txt"
  [ $rc -eq 0 ] || rc_all=1
done

echo "== 5) 逐专精逐拍（兜底 TOC，主门）==" | tee "$OUT/apl.txt"
for p in titan mop tbc vanilla; do
  COMPAT_PROFILE=$p APL_DIR=APL/$p $LUA tools/apl_ticks.lua > "$OUT/new-$p.txt" 2>"$OUT/new-$p.err"
  rc=$?
  d=$(diff "$OUT/new-$p.txt" "$BASE_TICKS/new-$p.txt" | wc -l)
  echo "  $p exit=$rc diff行=$d $(tail -1 "$OUT/new-$p.txt")" | tee -a "$OUT/apl.txt"
  [ $rc -eq 0 ] || rc_all=1
  [ "$d" -eq 0 ] || rc_all=1
done

echo "== 6) 逐 flavor TOC 逐专精逐拍（TOC 即装载清单）==" | tee "$OUT/apl-toc.txt"
for p in titan mop tbc vanilla; do
  case $p in titan) T=HuaGuDuo_Wrath;; mop) T=HuaGuDuo_Mists;; tbc) T=HuaGuDuo_TBC;; vanilla) T=HuaGuDuo_Vanilla;; esac
  COMPAT_PROFILE=$p HGD_TOC=$T.toc APL_DIR=APL/$p $LUA tools/apl_ticks.lua > "$OUT/toc-$p.txt" 2>&1
  rc=$?
  d=$(diff "$OUT/toc-$p.txt" "$BASE_TICKS/new-$p.txt" | wc -l)
  d2=$(diff "$OUT/toc-$p.txt" "$OUT/new-$p.txt" | wc -l)
  echo "  $p($T) exit=$rc 对M3基线diff=$d 对兜底TOC diff=$d2 $(tail -1 "$OUT/toc-$p.txt")" | tee -a "$OUT/apl-toc.txt"
  [ $rc -eq 0 ] || rc_all=1
  [ "$d" -eq 0 ] || rc_all=1
  [ "$d2" -eq 0 ] || rc_all=1
done

echo "== 7) 四套数据同端同时加载 ==" | tee "$OUT/aplall.txt"
for p in titan mop tbc vanilla; do
  COMPAT_PROFILE=$p APL_ALL=1 $LUA tools/apl_ticks.lua > "$OUT/all-$p.txt" 2>&1
  rc=$?
  d=$(diff "$OUT/all-$p.txt" "$OUT/new-$p.txt" | wc -l)
  echo "  $p exit=$rc 与单套diff行=$d $(tail -1 "$OUT/all-$p.txt")" | tee -a "$OUT/aplall.txt"
  [ $rc -eq 0 ] || rc_all=1
  [ "$d" -eq 0 ] || rc_all=1
done

echo "== 8) Node 静态 API（缺事实库 = 显式 N/A-未构建）==" | tee "$OUT/apistatic.txt"
# 不论事实库是否存在都调用脚本：存在则正常检查；缺失时脚本必须以退出码 3 输出 N/A-未构建。
# 这里不能用 shell 的 if 直接跳过 —— 跳过没有结论，N/A 才是可引用的门禁结论。
node tools/api_static_check.js 2>&1 | tee -a "$OUT/apistatic.txt"
rc_api=${PIPESTATUS[0]}
if [ "$rc_api" -eq 3 ]; then
  echo "  结论=N/A-未构建（事实库缺失；未执行检查，不计为通过）" | tee -a "$OUT/apistatic.txt"
  na_count=$((na_count + 1))
elif [ "$rc_api" -eq 0 ]; then
  echo "  结论=通过（已建事实库并完成检查）" | tee -a "$OUT/apistatic.txt"
else
  echo "  结论=失败（exit=$rc_api）" | tee -a "$OUT/apistatic.txt"
  rc_all=1
fi

echo "== 9) 表现层加载冒烟（兜底 + 四 flavor TOC）==" | tee "$OUT/uispec.txt"
for pair in titan:HuaGuDuo mop:HuaGuDuo_Mists tbc:HuaGuDuo_TBC vanilla:HuaGuDuo_Vanilla titan:HuaGuDuo_Wrath; do
  p=${pair%%:*}; t=${pair##*:}
  COMPAT_PROFILE=$p HGD_TOC=$t.toc $LUA tools/ui_smoke.lua > "$OUT/ui-$p-$t.txt" 2>&1
  rc=$?
  echo "  $p/$t exit=$rc $(tail -1 "$OUT/ui-$p-$t.txt")" | tee -a "$OUT/uispec.txt"
  [ $rc -eq 0 ] || rc_all=1
done

echo "== 10) 白名单打包 + 结构/哈希复算 ==" | tee "$OUT/package.txt"
rm -rf "$OUT/dist"
python3 tools/package.py --out "$OUT/dist" 2>&1 | tee -a "$OUT/package.txt"
[ "${PIPESTATUS[0]}" -eq 0 ] || rc_all=1
ZIP=$(ls "$OUT"/dist/*.zip 2>/dev/null | head -1)
if [ -n "$ZIP" ]; then
  python3 tools/package.py --verify "$ZIP" 2>&1 | tee -a "$OUT/package.txt"
  [ "${PIPESTATUS[0]}" -eq 0 ] || rc_all=1
  # 包内门禁：解压后只带 tools/ 复跑（tools 仅用于验证，不进包）
  rm -rf "$OUT/pkg" && mkdir -p "$OUT/pkg" && unzip -q "$ZIP" -d "$OUT/pkg"
  PKG="$OUT/pkg/HuaGuDuo"
  echo "  -- 包内语法 --" | tee -a "$OUT/package.txt"
  python3 /home/trae/m5-tools/syntax_check.py "$PKG" 2>&1 | tee -a "$OUT/package.txt"
  [ "${PIPESTATUS[0]}" -eq 0 ] || rc_all=1
  cp -r tools "$PKG/tools"
  ( cd "$PKG" && python3 tools/check_toc.py 2>&1 | tail -3 ) | tee -a "$OUT/package.txt"
  ( cd "$PKG" && python3 tools/check_toc.py >/dev/null 2>&1 ) || rc_all=1
  ( cd "$PKG" && node tools/check_flavor_discipline.js --core-zero > "$OUT/pkg-discipline.txt" 2>&1 ) || { echo "  包内纪律失败" | tee -a "$OUT/package.txt"; rc_all=1; }
  for p in titan mop tbc vanilla; do
    case $p in titan) T=HuaGuDuo_Wrath;; mop) T=HuaGuDuo_Mists;; tbc) T=HuaGuDuo_TBC;; vanilla) T=HuaGuDuo_Vanilla;; esac
    COMPAT_PROFILE=$p $LUA "$PKG/tools/compat_smoke.lua" > "$OUT/pkg-smoke-$p.txt" 2>&1
    rc=$?
    echo "  包内 冒烟 $p exit=$rc $(tail -1 "$OUT/pkg-smoke-$p.txt")" | tee -a "$OUT/package.txt"
    [ $rc -eq 0 ] || rc_all=1
    COMPAT_PROFILE=$p HGD_TOC=$T.toc APL_DIR=APL/$p $LUA "$PKG/tools/apl_ticks.lua" > "$OUT/pkg-toc-$p.txt" 2>&1
    rc=$?
    d=$(diff "$OUT/pkg-toc-$p.txt" "$BASE_TICKS/new-$p.txt" | wc -l)
    echo "  包内 逐拍 $p($T) exit=$rc diff行=$d $(tail -1 "$OUT/pkg-toc-$p.txt")" | tee -a "$OUT/package.txt"
    [ $rc -eq 0 ] || rc_all=1
    [ "$d" -eq 0 ] || rc_all=1
    COMPAT_PROFILE=$p HGD_TOC=$T.toc $LUA "$PKG/tools/ui_smoke.lua" > "$OUT/pkg-ui-$p.txt" 2>&1
    rc=$?
    echo "  包内 UI冒烟 $p exit=$rc $(tail -1 "$OUT/pkg-ui-$p.txt")" | tee -a "$OUT/package.txt"
    [ $rc -eq 0 ] || rc_all=1
  done
else
  echo "  未产出 zip" | tee -a "$OUT/package.txt"; rc_all=1
fi

echo "== 11) 开关零复位 / UI 残留回归（HGD_SEED_SV=1 预置存档 = 一次真实 /reload）==" | tee "$OUT/toggle.txt"
COMPAT_PROFILE=titan HGD_SEED_SV=1 $LUA tools/ui_smoke.lua > "$OUT/toggle-seed-titan.txt" 2>&1
rc=$?
echo "  兜底 titan 预置存档 exit=$rc $(tail -1 "$OUT/toggle-seed-titan.txt")" | tee -a "$OUT/toggle.txt"
[ $rc -eq 0 ] || rc_all=1
for p in titan mop tbc vanilla; do
  case $p in titan) T=HuaGuDuo_Wrath;; mop) T=HuaGuDuo_Mists;; tbc) T=HuaGuDuo_TBC;; vanilla) T=HuaGuDuo_Vanilla;; esac
  COMPAT_PROFILE=$p HGD_TOC=$T.toc HGD_SEED_SV=1 $LUA tools/ui_smoke.lua > "$OUT/toggle-seed-$p.txt" 2>&1
  rc=$?
  echo "  $p($T) 预置存档 exit=$rc $(tail -1 "$OUT/toggle-seed-$p.txt")" | tee -a "$OUT/toggle.txt"
  [ $rc -eq 0 ] || rc_all=1
done

echo "== 12) 版本隔离 A01/A03/A04/A06 断言与负向对照 ==" | tee "$OUT/isolation.txt"
for p in titan mop tbc vanilla unknown; do
  COMPAT_PROFILE=$p $LUA tools/isolation_fix_test.lua > "$OUT/iso-$p.txt" 2>&1
  rc=$?
  echo "  A01/A03 $p exit=$rc $(tail -1 "$OUT/iso-$p.txt")" | tee -a "$OUT/isolation.txt"
  [ $rc -eq 0 ] || rc_all=1
done
# A01 负向对照: 不加载治疗表时必须复现"恒 false"（用例本身断言该结果, 通过=bug 可复现）
COMPAT_PROFILE=tbc HGD_NO_HEAL_REG=1 $LUA tools/isolation_fix_test.lua > "$OUT/iso-negative.txt" 2>&1
rc=$?
echo "  A01 负向对照(不注册) exit=$rc $(grep '@NEGCTRL' "$OUT/iso-negative.txt") $(tail -1 "$OUT/iso-negative.txt")" | tee -a "$OUT/isolation.txt"
[ $rc -eq 0 ] || rc_all=1
# A02 负向对照: 事实库缺失时必须退出码 3 且输出 N/A-未构建, 不许"通过"
rm -rf /tmp/hgd-no-facts && mkdir -p /tmp/hgd-no-facts
node tools/api_static_check.js --facts /tmp/hgd-no-facts/api_facts.json > "$OUT/iso-a02-na.txt" 2>&1
rc=$?
if [ "$rc" -eq 3 ] && grep -q "N/A-未构建" "$OUT/iso-a02-na.txt"; then
  echo "  A02 负向对照 exit=3 且输出 N/A-未构建 (符合预期)" | tee -a "$OUT/isolation.txt"
else
  echo "  A02 负向对照失败: exit=$rc, 期望 3 + N/A-未构建" | tee -a "$OUT/isolation.txt"
  rc_all=1
fi
# A04/A06 断言在 tools/ui_smoke.lua §13（第 9/10/11 组已执行）；这里单独回读结论
for f in "$OUT"/ui-*.txt; do
  if grep -q "FAIL 13\." "$f" 2>/dev/null; then
    echo "  A04/A06 断言失败: $(basename "$f")" | tee -a "$OUT/isolation.txt"; rc_all=1
  fi
done
echo "  A04 门控与 A06 文档读数: 见第 9 组 ui_smoke §13（无 FAIL 即通过）" | tee -a "$OUT/isolation.txt"

echo "== 13) 语音/朗读下线校验 + 负向对照 ==" | tee "$OUT/voice.txt"
# 正向: 音频/语音模块/TOC/注册表全零 + 面板五页; 负向: 故意加回音频/TOC 行/Voice 引用/tts 键, 必须失败
python3 tools/check_audio_removed.py 2>&1 | tee -a "$OUT/voice.txt"
[ "${PIPESTATUS[0]}" -eq 0 ] || rc_all=1
python3 tools/check_audio_removed.py --negative all 2>&1 | tee -a "$OUT/voice.txt"
[ "${PIPESTATUS[0]}" -eq 0 ] || rc_all=1

echo "== 14) 纯色贴图字面量（实机纯绿面板回归）+ 负向对照 ==" | tee "$OUT/texture.txt"
# 正向: 产品代码零处 SetTexture(数字)/SetTexture(cv(); 负向: 别处注入三种字面量必须失败
python3 tools/check_texture_literal.py 2>&1 | tee -a "$OUT/texture.txt"
[ "${PIPESTATUS[0]}" -eq 0 ] || rc_all=1
python3 tools/check_texture_literal.py --negative all 2>&1 | tee -a "$OUT/texture.txt"
[ "${PIPESTATUS[0]}" -eq 0 ] || rc_all=1

{
  echo "总体 rc=$rc_all"
  [ "$na_count" -gt 0 ] && echo "显式 N/A 组数=$na_count（N/A-未构建，不计为通过）"
} | tee -a "$OUT/SUMMARY.txt"
exit $rc_all
