#!/usr/bin/env node
/**
 * 层级纪律检查（M1 门禁）：客户端 flavor 差异只允许写在 Core/Compat.lua。
 *
 * 规则来源：PROCESS.md §5 的 Compat 模块约束、contracts/engine_api.md §6
 * （特性探测后降级，禁止向 _G 注入同名兜底）。
 *
 * 检查内容：
 *   1. Core/Compat.lua 存在，且 HuaGuDuo.toc 在 Engine.lua 之前加载它；
 *   2. 除 Core/Compat.lua 外，业务文件不得出现客户端命名空间/版本探测标识：
 *      WOW_PROJECT_ID / GetBuildInfo / C_UnitAuras / C_Spell / C_SpecializationInfo /
 *      C_SpellBook / C_Container / C_Item / C_Secrets / AuraUtil
 *   3. 诊断输出允许读原始接口：写在 `--@compat-allow <原因>` 与 `--@compat-end`
 *      之间的行不计违规（只打印、不参与业务分支），数量单独统计；
 *   4. 已知例外按文件登记（FRAMEWORK_EXCEPTIONS），必须写明原因。
 *
 * 用法：node tools/check_flavor_discipline.js
 * 退出码：0 通过；1 有违规；2 环境/结构问题（缺文件等）。
 */
'use strict';

const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
const COMPAT_FILE = 'Core/Compat.lua';
const TOC = 'HuaGuDuo.toc';

const TOKENS = [
  'WOW_PROJECT_ID',
  'GetBuildInfo',
  'C_UnitAuras',
  'C_Spell',
  'C_SpecializationInfo',
  'C_SpellBook',
  'C_Container',
  'C_Item',
  'C_Secrets',
  'AuraUtil',
];

// 文件级例外：导入沙箱需要按"导入的 APL 视角"构造环境（含 WOW_PROJECT_ID/物品接口），
// 属于 APL 解码边界而非本插件运行时兼容，M1 不动；见 docs/design/m1-compat-layer.md §6
const FRAMEWORK_EXCEPTIONS = {
  'APL_Importer.lua': 'APL 导入沙箱：为被导入的 APL 构造客户端环境，属解码边界',
};

const SKIP_DIRS = new Set(['Libs', 'tools', 'docs', 'node_modules', '.git']);

function collectLua(dir, out) {
  for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
    const p = path.join(dir, e.name);
    if (e.isDirectory()) {
      if (SKIP_DIRS.has(e.name)) continue;
      collectLua(p, out);
    } else if (e.name.endsWith('.lua')) {
      out.push(path.relative(ROOT, p).split(path.sep).join('/'));
    }
  }
  return out;
}

function check() {
  // 1. 文件与加载顺序
  const compatAbs = path.join(ROOT, COMPAT_FILE);
  if (!fs.existsSync(compatAbs)) {
    console.error(`${COMPAT_FILE} 不存在：兼容层是 M1 的前置条件`);
    process.exit(2);
  }
  const tocLines = fs.readFileSync(path.join(ROOT, TOC), 'utf8').split(/\r?\n/);
  const idxCompat = tocLines.findIndex((l) => /^Core\\Compat\.lua\s*$/.test(l));
  const idxEngine = tocLines.findIndex((l) => /^Engine\.lua\s*$/.test(l));
  if (idxCompat < 0) {
    console.error(`${TOC} 未加载 ${COMPAT_FILE}`);
    process.exit(2);
  }
  if (idxEngine >= 0 && idxCompat > idxEngine) {
    console.error(`${TOC} 中 ${COMPAT_FILE} 必须排在 Engine.lua 之前`);
    process.exit(2);
  }

  // 2. 逐文件扫描
  const files = collectLua(ROOT, []).filter((f) => f !== COMPAT_FILE);
  const violations = [];
  const allowed = [];
  const aplFiles = [];
  for (const rel of files) {
    const abs = path.join(ROOT, rel);
    const lines = fs.readFileSync(abs, 'utf8').split(/\r?\n/);
    // APL_*.lua 是专精循环数据，M1 不改（含冻结项）；其直调命名空间的清单在方案 §6 里登记，
    // 属 M2「APL 运行期按端裁剪」范围，这里只统计不判违规。
    const isAplData = /^APL_[^/]+\.lua$/.test(rel);
    let inAllow = false;
    lines.forEach((line, i) => {
      if (/--@compat-allow/.test(line)) { inAllow = true; return; }
      if (/--@compat-end/.test(line)) { inAllow = false; return; }
      if (/^\s*--/.test(line)) return; // 纯注释行不算（说明性提及）
      const hit = TOKENS.find((t) => line.includes(t));
      if (!hit) return;
      const rec = { file: rel, line: i + 1, token: hit, snippet: line.trim().slice(0, 90) };
      if (inAllow || FRAMEWORK_EXCEPTIONS[rel]) { allowed.push(rec); return; }
      if (isAplData) { aplFiles.push(rec); return; }
      violations.push(rec);
    });
  }

  console.log(`层级纪律检查：扫描 ${files.length} 个 .lua（跳过 ${COMPAT_FILE} / Libs / tools）`);
  console.log(`  加载顺序：${TOC} 第 ${idxCompat + 1} 行加载 ${COMPAT_FILE}（Engine.lua 第 ${idxEngine + 1} 行）`);
  console.log(`  允许项：${allowed.length} 处（诊断只读探测 + 已登记例外）`);
  if (FRAMEWORK_EXCEPTIONS) {
    for (const [f, why] of Object.entries(FRAMEWORK_EXCEPTIONS)) {
      console.log(`    - ${f}: ${why}`);
    }
  }
  console.log(`  APL 数据文件越界项：${aplFiles.length} 处（M1 不改，登记为 M2 收敛范围）`);
  if (violations.length) {
    console.log(`  违规：${violations.length} 处`);
    for (const v of violations) {
      console.log(`    ${v.file}:${v.line}  ${v.token}  ${v.snippet}`);
    }
    return 1;
  }
  console.log('  违规：0 处 — 通过');
  return 0;
}

process.exit(check());
