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
 *   5. [M2 Step 0] 直调原生 API 清单：14 个跨版本敏感 API 的逐处计数，
 *      与 docs/design/m2-api-convergence.md §1 的冻结快照对拍。
 *      [2026-12-29 M5 / m2 §3 Step 6] 由 warning 升 error：APL 数据池走 Core/APLEnv 环境注入，
 *      保留为白名单；其余文件只允许下面 API_RESIDUAL_ALLOWLIST 里登记过的残留项，
 *      新增/超量即判失败（--api-warn 可临时退回旧口径，仅供诊断）。
 *
 * 用法：node tools/check_flavor_discipline.js [--core-zero] [--api-warn]
 * 退出码：0 通过；1 有违规（或有 --core-zero 且核心层未清零；或直调 API 越界）；2 环境/结构问题（缺文件等）。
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
  'APL/APL_Importer.lua': 'APL 导入沙箱：为被导入的 APL 构造客户端环境，属解码边界',
};

// M3：APL 数据按 flavor 归到 APL/<titan|mop|tbc|vanilla>/APL_*.lua，
// 装载器/导入器留在 APL/ 根（属基础设施，按普通文件判纪律）。
const APL_DATA_RE = /^APL\/(titan|mop|tbc|vanilla)\/APL_[^/]+\.lua$/;
const isAplDataFile = (f) => APL_DATA_RE.test(f);

const SKIP_DIRS = new Set(['Libs', 'tools', 'docs', 'node_modules', '.git']);

// ============================================================
// M2 Step 0：直调原生 API 清单
// 依据 docs/design/m2-api-convergence.md §1.3 的 14 个跨版本敏感 API。
// 计数口径（与本文档 §1.4 冻结快照一致）：
//   - 按"出现次数"计（一行内两处算两处）；正则 (?<![.\w])API\s*\( 排除 C_Spell.xxx( 形式；
//   - 纯注释行不计（说明性提及不算调用）；
//   - `--@compat-allow` 与 `--@compat-end` 之间的诊断只读探测不计（与上面第 3 条同口径）。
// 冻结基线取自 Step 0 实施前（refactor/unified @ ea64cc8）。
// 这里是 warning 级：只打印与对拍，不单独决定退出码；核心层清零由 --core-zero 强制。
// ============================================================
const SENSITIVE_APIS = [
  'GetSpellTexture',
  'GetSpellInfo',
  'UnitChannelInfo',
  'UnitCastingInfo',
  'GetSpellCooldown',
  'IsSpellInRange',
  'IsSpellKnown',
  'UnitBuff',
  'UnitDebuff',
  'UnitAura',
  'GetItemSpell',
  'GetInventoryItemCooldown',
  'GetSpellCharges',
  'GetSpellPowerCost',
];

// 核心层三件套：M2 内必须清零（方案 §3 Step 1/2）
// [2026-12-29 M4 目录归位] 路径随文件迁入 Core/，判定口径不变
const CORE_ZERO_FILES = ['Core/Engine.lua', 'Core/AuraQuery.lua', 'Core/Executor.lua'];

// [2026-12-29 M5 / m2-api-convergence.md §3 Step 6] 直调原生 API 升 error 后的白名单。
// 口径：APL 数据池（APL/<flavor>/APL_*.lua）走 Core/APLEnv 的环境注入，属既定方案（m2 方案 C），
// 不计入本白名单；这里只登记"非 APL 池"的已知残留，且必须是**精确处数**（多一处即失败）。
const API_RESIDUAL_ALLOWLIST = {
  'APL/APL_Importer.lua': { n: 1, why: '导入沙箱解码边界（FRAMEWORK_EXCEPTIONS 同款例外）' },
  'APL/HGD_APLUtil.lua': { n: 5, why: '熊猫人治疗公共层，按 m3 设计文档 §9 R4 单专精推进' },
};

const API_BASELINE = {
  total: 551,
  apl: 446,
  core: 0, // 由 files 派生
  // [2026-12-29 M4] 路径键随目录归位更新; M4 目标: UI/HGD 两栏由 19/5 收敛到 0,
  // 收敛后合计从 641 降到 611(APL 数据层 6 处越界项按 M3 设计文档 §9 R4 留待后续)
  files: {
    'Core/AuraQuery.lua': 9,
    'Core/Engine.lua': 10,
    'Core/Executor.lua': 62,
    'UI/UI.lua': 19,
    'Data/*': 5,
  },
};

function scanSensitiveApis(files) {
  const recs = [];
  for (const rel of files) {
    const lines = fs.readFileSync(path.join(ROOT, rel), 'utf8').split(/\r?\n/);
    let inAllow = false;
    lines.forEach((line, i) => {
      if (/--@compat-allow/.test(line)) { inAllow = true; return; }
      if (/--@compat-end/.test(line)) { inAllow = false; return; }
      if (/^\s*--/.test(line)) return;
      if (inAllow) return;
      for (const api of SENSITIVE_APIS) {
        const re = new RegExp('(?<![.\\w])' + api + '\\s*\\(', 'g');
        const hits = line.match(re);
        if (hits) {
          for (let k = 0; k < hits.length; k++) recs.push({ file: rel, line: i + 1, api });
        }
      }
    });
  }
  return recs;
}

function reportSensitiveApis(files) {
  const recs = scanSensitiveApis(files);
  const byFile = {};
  const byApi = {};
  for (const r of recs) {
    byFile[r.file] = (byFile[r.file] || 0) + 1;
    byApi[r.api] = (byApi[r.api] || 0) + 1;
  }
  const isApl = isAplDataFile;
  const aplTotal = recs.filter((r) => isApl(r.file)).length;
  const coreTotal = recs.filter((r) => CORE_ZERO_FILES.includes(r.file)).length;
  const otherRecs = recs.filter((r) => !isApl(r.file) && !CORE_ZERO_FILES.includes(r.file));

  console.log('');
  console.log(`直调原生 API 清单（${SENSITIVE_APIS.length} 个跨版本敏感 API，M2 Step 0 冻结口径）：`);
  console.log(`  合计 ${recs.length} 处（冻结基线 ${API_BASELINE.total}，较基线 ${fmtDelta(recs.length - API_BASELINE.total)}）`);
  console.log(`    APL 数据/导入层 ${aplTotal} 处（基线 ${API_BASELINE.apl}，较基线 ${fmtDelta(aplTotal - API_BASELINE.apl)}）→ M3 处理`);
  console.log(`    核心层 Engine/AuraQuery/Executor ${coreTotal} 处（基线 ${Object.entries(API_BASELINE.files)
    .filter(([f]) => CORE_ZERO_FILES.includes(f)).reduce((s, [, v]) => s + v, 0)}）→ M2 清零目标`);
  console.log(`    其余 UI/HGD_* ${otherRecs.length} 处 → M4/后续处理`);
  console.log('  按文件：');
  for (const f of Object.keys(byFile).sort((a, b) => byFile[b] - byFile[a])) {
    const mark = CORE_ZERO_FILES.includes(f) ? ' [核心层·M2清零]' : (isApl(f) ? ' [APL·M3]' : '');
    console.log(`    ${f}: ${byFile[f]}${mark}`);
  }
  console.log('  按 API：');
  for (const a of SENSITIVE_APIS) {
    if (byApi[a]) console.log(`    ${a}: ${byApi[a]}`);
  }

  const coreHits = recs.filter((r) => CORE_ZERO_FILES.includes(r.file));
  if (coreHits.length) {
    console.log(`  核心层残留 ${coreHits.length} 处：`);
    for (const r of coreHits) console.log(`    ${r.file}:${r.line}  ${r.api}()`);
  }
  // [2026-12-29 M5] 直调 API 升 error：非 APL 池文件只允许白名单里的精确残留。
  const overLimit = [];
  for (const [f, n] of Object.entries(byFile)) {
    if (isApl(f) || CORE_ZERO_FILES.includes(f)) continue;
    const allow = API_RESIDUAL_ALLOWLIST[f];
    if (!allow) { overLimit.push({ file: f, n, want: 0, why: '未登记（应改走 Compat）' }); continue; }
    if (n > allow.n) overLimit.push({ file: f, n, want: allow.n, why: allow.why });
  }
  for (const [f, allow] of Object.entries(API_RESIDUAL_ALLOWLIST)) {
    if ((byFile[f] || 0) < allow.n) {
      console.log(`  白名单可收紧：${f} 由 ${allow.n} 降到 ${byFile[f] || 0}（改 API_RESIDUAL_ALLOWLIST 同步）`);
    }
  }
  return { coreLeft: coreHits.length, other: otherRecs.length, overLimit };
}

function fmtDelta(n) {
  if (n === 0) return '持平';
  return n > 0 ? `+${n}` : `${n}`;
}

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
  // [2026-12-29 M5 多 TOC] 方案 §6 要求每个 TOC 的第一项都是兼容层，逐 TOC 判定而不是只看兜底。
  const compatAbs = path.join(ROOT, COMPAT_FILE);
  if (!fs.existsSync(compatAbs)) {
    console.error(`${COMPAT_FILE} 不存在：兼容层是 M1 的前置条件`);
    process.exit(2);
  }
  const tocFiles = fs.readdirSync(ROOT)
    .filter((f) => /^HuaGuDuo(_[A-Za-z]+)?\.toc$/.test(f))
    .sort();
  if (!tocFiles.includes(TOC)) {
    console.error(`缺少兜底 TOC ${TOC}`);
    process.exit(2);
  }
  for (const fn of tocFiles) {
    const tocLines = fs.readFileSync(path.join(ROOT, fn), 'utf8').split(/\r?\n/);
    const entries = tocLines.filter((l) => {
      const s = l.trim();
      return s && !s.startsWith('#');
    });
    const idxCompat = tocLines.findIndex((l) => /^Core\\Compat\.lua\s*$/.test(l));
    const idxEngine = tocLines.findIndex((l) => /^(Core\\)?Engine\.lua\s*$/.test(l));
    if (idxCompat < 0) {
      console.error(`${fn} 未加载 ${COMPAT_FILE}`);
      process.exit(2);
    }
    if (idxEngine >= 0 && idxCompat > idxEngine) {
      console.error(`${fn} 中 ${COMPAT_FILE} 必须排在 Engine.lua 之前`);
      process.exit(2);
    }
    if (!/^Core\\Compat\.lua$/.test(entries[0])) {
      console.error(`${fn} 的第一个加载项必须是 Core\\Compat.lua，实际是 ${entries[0]}`);
      process.exit(2);
    }
  }
  const tocLines = fs.readFileSync(path.join(ROOT, TOC), 'utf8').split(/\r?\n/);
  const idxCompat = tocLines.findIndex((l) => /^Core\\Compat\.lua\s*$/.test(l));
  const idxEngine = tocLines.findIndex((l) => /^(Core\\)?Engine\.lua\s*$/.test(l));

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
    const isAplData = isAplDataFile(rel);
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
  console.log(`  APL 数据文件越界项：${aplFiles.length} 处（APL 池走 Core/APLEnv 环境注入，保留白名单）`);
  const apiWarn = process.argv.includes('--api-warn');
  const coreZero = process.argv.includes('--core-zero');
  const apiReport = reportSensitiveApis(files);
  let apiFailed = false;
  if (apiReport.overLimit.length) {
    console.log(`  直调 API 越界：${apiReport.overLimit.length} 个文件（${apiWarn ? '--api-warn：仅警告' : '判失败'}）`);
    for (const o of apiReport.overLimit) {
      console.log(`    ${o.file}: ${o.n} 处（允许 ${o.want}）— ${o.why}`);
    }
    apiFailed = !apiWarn;
  } else {
    console.log(`  直调 API：除白名单 ${Object.keys(API_RESIDUAL_ALLOWLIST).length} 个文件外均为 0 处 — 通过`);
  }
  if (coreZero && apiReport.coreLeft > 0) {
    console.log(`  核心层未清零：${apiReport.coreLeft} 处（--core-zero 下判失败）`);
    return 1;
  }
  if (violations.length) {
    console.log(`  违规：${violations.length} 处`);
    for (const v of violations) {
      console.log(`    ${v.file}:${v.line}  ${v.token}  ${v.snippet}`);
    }
    return 1;
  }
  if (apiFailed) return 1;
  console.log('  违规：0 处 — 通过');
  return 0;
}

process.exit(check());
