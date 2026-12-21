#!/usr/bin/env node
/**
 * Build a local, evidence-backed API factbase for HuaGuDuo.
 *
 * Sources (in priority order):
 *   1. Blizzard generated API documentation shipped in wow-ui-source product
 *      `titan`, ref 3.80.2 (tag -> commit -> snapshot).
 *   2. Blizzard_Deprecated* Lua shims from the same snapshot (CVar-gated).
 *   3. The installed client binaries' identifier string tables.
 *
 * Absolutely no values are inferred. Fields without evidence are the literal
 * string "待实测".
 *
 * Usage:
 *   node tools/build_api_factbase.js
 *   node tools/build_api_factbase.js --client-dir "<客户端根目录>"
 */
'use strict';

const fs = require('fs');
const os = require('os');
const path = require('path');
const cp = require('child_process');

const ROOT = path.resolve(__dirname, '..');
const TBD = '待实测';
const SOURCE_ID = 'wow-ui-source';
const PRODUCT = 'titan';

function arg(name, def) {
  const i = process.argv.indexOf('--' + name);
  return i >= 0 && process.argv[i + 1] ? process.argv[i + 1] : def;
}

const REF = arg('ref', '3.80.2');
const CLIENT_DIR = arg('client-dir', '');
if (!CLIENT_DIR) {
  console.error('缺少 --client-dir：请指定客户端安装根目录（例如 <WoW 安装目录>/_classic_xxx_）。');
  process.exit(2);
}
const OUT_DIR = path.resolve(ROOT, arg('out-dir', 'docs/qa/api_factbase'));
const WOWDOC_HOME = arg('wowdoc-home', path.join(os.homedir(), '.wowdoc'));
const REPO = path.join(WOWDOC_HOME, 'repositories', 'wow-ui-source.git');

function run(cmd, args, opts) {
  const r = cp.spawnSync(cmd, args, {
    encoding: null,
    maxBuffer: 256 * 1024 * 1024,
    windowsHide: true,
    ...opts,
  });
  if (r.error) throw r.error;
  if (r.status !== 0) {
    throw new Error(cmd + ' ' + args.join(' ') + ' failed: ' + (r.stderr ? r.stderr.toString('utf8') : ''));
  }
  return r.stdout;
}
function runText(cmd, args, opts) {
  return run(cmd, args, opts).toString('latin1');
}

function walk(dir, out) {
  for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
    const p = path.join(dir, e.name);
    if (e.isDirectory()) walk(p, out);
    else out.push(p);
  }
}

function ensureDir(p) {
  fs.mkdirSync(p, { recursive: true });
}

// ---------------------------------------------------------------------------
// 1. Resolve the wowdoc snapshot and extract the two source subtrees.
// ---------------------------------------------------------------------------
const commit = runText('git', ['--git-dir=' + REPO, 'rev-parse', REF + '^{commit}']).trim();
if (!/^[0-9a-f]{40}$/.test(commit)) throw new Error('cannot resolve ' + REF + ' to a commit');
console.log('wowdoc snapshot:', SOURCE_ID, PRODUCT, REF, commit);

const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'hgd-api-'));
const docsDir = path.join(tmp, 'apidocs');
const depDir = path.join(tmp, 'deprecated');
ensureDir(docsDir);
ensureDir(depDir);

function gitArchive(paths, dest) {
  const zip = path.join(tmp, 'archive-' + Math.random().toString(36).slice(2) + '.zip');
  run('git', ['--git-dir=' + REPO, 'archive', '--format=zip', '-o', zip, commit, ...paths]);
  run('tar', ['-xf', zip, '-C', dest]);
  fs.unlinkSync(zip);
}

console.log('extracting generated API documentation...');
gitArchive(['Interface/AddOns/Blizzard_APIDocumentationGenerated'], docsDir);

const deprecatedTop = runText('git', ['--git-dir=' + REPO, 'ls-tree', '-d', '--name-only', commit, 'Interface/AddOns/'])
  .split(/\r?\n/)
  .filter(Boolean)
  .filter(p => /\/Blizzard_Deprecated/.test(p));
console.log('extracting', deprecatedTop.length, 'deprecated modules...');
for (const p of deprecatedTop) gitArchive([p], depDir);

// ---------------------------------------------------------------------------
// 2. Parse generated API documentation via LuaJIT.
// ---------------------------------------------------------------------------
const docsRoot = path.join(docsDir, 'Interface/AddOns/Blizzard_APIDocumentationGenerated');
const docFiles = [];
walk(docsRoot, docFiles);
const manifest = path.join(tmp, 'apidocs-manifest.txt');
fs.writeFileSync(manifest, docFiles.join('\n'));
const apidocsJson = path.join(tmp, 'apidocs.json');
console.log('loading', docFiles.length, 'documentation files...');
run('luajit', [path.join(ROOT, 'tools/extract_apidocs.lua'), manifest, apidocsJson]);
const apidocs = JSON.parse(fs.readFileSync(apidocsJson, 'utf8'));

const docsByName = new Map();
const docFileByPath = new Map();
for (const d of apidocs.docs) {
  const ns = d.Namespace || null;
  const src = d.__sourceFile || '';
  const rel = src.startsWith(docsRoot) ? path.relative(path.join(docsDir, 'Interface/AddOns'), src).replace(/\\/g, '/') : src;
  docFileByPath.set(rel, fs.readFileSync(src, 'utf8'));
  for (const f of (d.Functions || [])) {
    const full = ns ? ns + '.' + f.Name : f.Name;
    if (docsByName.has(full)) continue;
    docsByName.set(full, { doc: d, fn: f, ns, file: rel });
  }
}
console.log('indexed generated API functions:', docsByName.size);

function docLine(fileRel, fnName) {
  const text = docFileByPath.get(fileRel);
  if (!text) return null;
  const lines = text.split(/\r?\n/);
  const re = new RegExp('Name\\s*=\\s*"' + fnName.replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + '"');
  for (let i = 0; i < lines.length; i++) if (re.test(lines[i])) return i + 1;
  return null;
}

// ---------------------------------------------------------------------------
// 3. Parse deprecated shims (all deprecated modules are CVar-gated).
// ---------------------------------------------------------------------------
const depFiles = [];
walk(depDir, depFiles);
const deprecated = new Map();
for (const f of depFiles.filter(x => x.endsWith('.lua'))) {
  const text = fs.readFileSync(f, 'utf8');
  const lines = text.split(/\r?\n/);
  const rel = path.relative(path.join(depDir, 'Interface/AddOns'), f).replace(/\\/g, '/');
  const gated = lines.slice(0, 12).some(l => /loadDeprecationFallbacks/.test(l));
  let pending = null;
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i];
    let m = line.match(/^\s*function\s+([A-Za-z_]\w*)\s*\(([^)]*)\)/);
    let name = null, params = null, alias = null;
    if (m) { name = m[1]; params = m[2]; }
    if (!m) {
      m = line.match(/^\s*([A-Za-z_]\w*)\s*=\s*function\s*\(([^)]*)\)/);
      if (m) { name = m[1]; params = m[2]; }
    }
    if (!m) {
      m = line.match(/^\s*([A-Za-z_]\w*)\s*=\s*([A-Za-z_][\w.]*)\s*;?\s*$/);
      if (m) { name = m[1]; alias = m[2]; }
    }
    if (name) {
      const args = params == null ? null : params.split(',').map(s => s.trim()).filter(Boolean);
      const rec = {
        name,
        file: rel,
        line: i + 1,
        params: args,
        alias,
        gated,
        returnsNil: false,
        returnEvidence: null,
      };
      // Look ahead for an explicit `return nil` before the next top-level definition.
      for (let j = i + 1; j < Math.min(lines.length, i + 220); j++) {
        if (/^\s*(function\s+[A-Za-z_]|[A-Za-z_]\w*\s*=\s*function\b)/.test(lines[j]) && j > i + 1) break;
        if (/return\s+nil\b/.test(lines[j])) {
          rec.returnsNil = true;
          rec.returnEvidence = rel + ':' + (j + 1);
          break;
        }
      }
      // Blizzard_DeprecatedSpecialization ships one file per ruleset and the
      // TOC expands [Game]. For titan 3.80.2 the project baseline recorded the
      // Wrath variant as the loaded one; prefer it when duplicates exist.
      const preferredVariant = PRODUCT === 'titan' ? /Deprecated_Specialization_Wrath\.lua$/ : null;
      const prev = deprecated.get(name);
      if (!prev || (preferredVariant && preferredVariant.test(rel) && !preferredVariant.test(prev.file))) {
        deprecated.set(name, rec);
      }
      pending = rec;
    }
  }
}
console.log('indexed deprecated shims:', deprecated.size);

// ---------------------------------------------------------------------------
// 4. Scan addon Lua for global reads/writes and namespaced accesses.
// ---------------------------------------------------------------------------
const addonFiles = [];
walk(ROOT, addonFiles);
const luaFiles = addonFiles.filter(f => f.endsWith('.lua'));
const reads = new Map();   // name -> [{file,line}]
const writes = new Map();
const namespaced = new Map(); // C_X.Y -> [{file,line}]

function addRef(map, name, file, line) {
  if (!map.has(name)) map.set(name, []);
  const arr = map.get(name);
  if (!arr.some(r => r.file === file && r.line === line)) arr.push({ file, line });
}
const relRoot = p => path.relative(ROOT, p).replace(/\\/g, '/');

let luacVersion = '';
try { luacVersion = runText('luac', ['-v']).trim(); } catch (e) {
  throw new Error('luac (Lua 5.4) is required for bytecode-based global analysis: ' + e.message);
}

for (const f of luaFiles) {
  let out;
  try {
    out = runText('luac', ['-l', '-l', f]);
  } catch (e) {
    console.error('LUAC FAIL', relRoot(f), e.message);
    continue;
  }
  for (const line of out.split(/\r?\n/)) {
    let m = line.match(/\[(\d+)\]\s+GETTABUP\s+\d+\s+\d+\s+\d+\s+;\s+_ENV\s+"([^"]+)"/);
    if (m) { addRef(reads, m[2], relRoot(f), +m[1]); continue; }
    m = line.match(/\[(\d+)\]\s+SETTABUP\s+\d+\s+\d+\s+\d+\s+;\s+_ENV\s+"([^"]+)"/);
    if (m) addRef(writes, m[2], relRoot(f), +m[1]);
  }
  // Namespaced field accesses (C_*, AuraUtil, ...). These are not visible as
  // plain globals in the bytecode because the namespace table is a global.
  const src = fs.readFileSync(f, 'utf8').split(/\r?\n/);
  src.forEach((line, i) => {
    let m;
    const re = /\b(C_[A-Za-z0-9_]+|AuraUtil)\.([A-Za-z0-9_]+)/g;
    while ((m = re.exec(line))) addRef(namespaced, m[1] + '.' + m[2], relRoot(f), i + 1);
  });
  // Source-level global writes inside nested functions compile to SETTABLE on
  // _ENV, so supplement the bytecode with a conservative textual scan.
  src.forEach((line, i) => {
    let m = line.match(/^\s*([A-Za-z_]\w*)\s*=\s*[^=]/);
    if (m && !/^\s*local\b/.test(line)) addRef(writes, m[1], relRoot(f), i + 1);
    m = line.match(/^\s*function\s+([A-Za-z_]\w*)\s*\(/);
    if (m) addRef(writes, m[1], relRoot(f), i + 1);
    m = line.match(/^\s*_G\.([A-Za-z_]\w*)\s*=/);
    if (m) addRef(writes, m[1], relRoot(f), i + 1);
  });
}
console.log('addon global reads:', reads.size, 'writes:', writes.size, 'namespaced:', namespaced.size);

// ---------------------------------------------------------------------------
// 5. Client binary identifier table (local evidence only; never uploaded).
// ---------------------------------------------------------------------------
console.log('scanning client binaries for identifier strings...');
const clientTokens = new Set();
const clientDotted = new Set();
const clientByFile = new Map();
const clientFiles = [path.join(CLIENT_DIR, 'WowClassic.exe'), path.join(CLIENT_DIR, 'WowClassic_loader.dll')];
const clientMeta = [];
const crypto = require('crypto');
for (const f of clientFiles) {
  if (!fs.existsSync(f)) {
    clientMeta.push({ file: f, exists: false });
    clientByFile.set(f, { tokens: new Set(), dotted: new Set() });
    continue;
  }
  const buf = fs.readFileSync(f);
  const fileTokens = new Set();
  const fileDotted = new Set();
  const isId = b => (b >= 0x41 && b <= 0x5a) || (b >= 0x61 && b <= 0x7a) || (b >= 0x30 && b <= 0x39) || b === 0x5f;
  let start = -1;
  for (let i = 0; i <= buf.length; i++) {
    const b = i < buf.length ? buf[i] : 0;
    if (isId(b) || b === 0x2e) {
      if (start < 0) start = i;
    } else {
      if (start >= 0) {
        const len = i - start;
        if (len >= 3 && len <= 96) {
          const s = buf.toString('latin1', start, i);
          if (/^[A-Za-z_][A-Za-z0-9_]*(\.[A-Za-z_][A-Za-z0-9_]*)*$/.test(s)) {
            if (s.includes('.')) { fileDotted.add(s); clientDotted.add(s); }
            else { fileTokens.add(s); clientTokens.add(s); }
          }
        }
        start = -1;
      }
    }
  }
  clientByFile.set(f, { tokens: fileTokens, dotted: fileDotted });
  clientMeta.push({
    file: f,
    exists: true,
    bytes: buf.length,
    sha256: crypto.createHash('sha256').update(buf).digest('hex'),
    identifierTokens: fileTokens.size,
    dottedTokens: fileDotted.size,
  });
}
console.log('client identifier tokens:', clientTokens.size, 'dotted:', clientDotted.size);

// ---------------------------------------------------------------------------
// 6. Classify and build records.
// ---------------------------------------------------------------------------
const LUA_STDLIB = new Set(('assert collectgarbage dofile error getmetatable ipairs load loadfile loadstring next pairs pcall print rawequal rawget rawlen rawset require select setmetatable tonumber tostring type unpack xpcall coroutine debug io math os package string table utf8 bit jit _G _VERSION _ENV setfenv getfenv').split(' '));
const LUA_ALIASES = new Set(('tinsert tremove wipe strtrim strlen strmatch strsub strfind strlower strupper format gsub min max abs ceil floor time date').split(' '));
const UI_GLOBALS = new Set(('CreateFrame UIParent GameTooltip GameFontNormalSmall TextureUtil CreateFramePool CreateTexturePool AuraUtil SecureHandler_OnLoad SecureHandlerExecute SecureHandlerWrapScript RegisterStateDriver UnregisterStateDriver SetOverrideBindingClick ClearOverrideBindings PlaySound PlaySoundFile debugstack WriteFile CombatLogGetCurrentEventInfo').split(' '));
const LIBRARY_GLOBALS = new Set('LibStub LibCustomGlow'.split(' '));

function lookupDocs(name) {
  return docsByName.get(name) || null;
}

function signatureFromDoc(d) {
  const fn = d.fn;
  const args = (fn.Arguments || []).map(a => ({
    name: a.Name,
    type: a.Type,
    nilable: a.Nilable === true,
    ...(a.Default === true ? { default: true } : {}),
  }));
  // A trailing arg marked Nilable=true or Default=true can be omitted; Lua
  // treats an omitted trailing argument as nil. This is an evidence-based
  // minimum, not a guess about undocumented defaults.
  let minArgs = args.length;
  while (minArgs > 0 && (args[minArgs - 1].nilable === true || args[minArgs - 1].default === true)) minArgs--;
  const returns = (fn.Returns || []).map(r => ({
    name: r.Name,
    type: r.Type,
    nilable: r.Nilable === true,
    ...(r.InnerType ? { innerType: r.InnerType } : {}),
  }));
  return {
    args,
    returns,
    minArgs,
    maxArgs: args.length,
    evidence: d.file + (docLine(d.file, fn.Name) ? ':' + docLine(d.file, fn.Name) : '') +
      ' (wow-ui-source titan ' + REF + ' @ ' + commit.slice(0, 7) + ')',
  };
}

function nilFromDoc(d) {
  const fn = d.fn;
  if (fn.MayReturnNothing === true) return { value: true, evidence: '生成式文档 MayReturnNothing=true' };
  const returns = fn.Returns || [];
  if (returns.some(r => r.Nilable === true)) {
    return { value: true, evidence: '生成式文档 Returns 含 Nilable=true' };
  }
  if (returns.length > 0) {
    return { value: false, evidence: '生成式文档 Returns 全部 Nilable=false，且未标记 MayReturnNothing' };
  }
  return { value: false, evidence: '生成式文档未声明 Returns（无返回值）' };
}

function protectedFromDoc(d) {
  const fn = d.fn;
  const flags = [];
  if (fn.HasRestrictions === true) flags.push('HasRestrictions=true');
  if (fn.IsProtectedFunction === true) flags.push('IsProtectedFunction=true');
  if (fn.IsNotSecure === false) flags.push('IsNotSecure=false');
  if (flags.length) return { value: true, evidence: '生成式文档 ' + flags.join(', ') };
  return {
    value: false,
    evidence: '生成式文档未标记 HasRestrictions / IsProtectedFunction / IsNotSecure=false；未标记不等于运行时一定无保护，战斗内调用仍以实测为准',
  };
}

const overridesPath = path.join(OUT_DIR, 'overrides.json');
const overrides = fs.existsSync(overridesPath) ? JSON.parse(fs.readFileSync(overridesPath, 'utf8')) : {};

// Names used by the addon, plus the modern replacements of deprecated globals.
const referencedNames = new Set([...reads.keys(), ...namespaced.keys()]);
const relatedNames = new Set();
const RELATED = {
  UnitBuff: ['C_UnitAuras.GetBuffDataByIndex'],
  UnitDebuff: ['C_UnitAuras.GetDebuffDataByIndex'],
  UnitAura: ['C_UnitAuras.GetAuraDataByIndex'],
  GetTalentInfo: ['C_SpecializationInfo.GetTalentInfo'],
  GetItemCooldown: ['C_Item.GetItemCooldown', 'C_Container.GetItemCooldown'],
  IsEncounterInProgress: ['C_InstanceEncounter.IsEncounterInProgress'],
  GetSpellInfo: ['C_Spell.GetSpellInfo'],
  GetSpellCooldown: ['C_Spell.GetSpellCooldown'],
  GetSpellCharges: ['C_Spell.GetSpellCharges'],
  GetSpellPowerCost: ['C_Spell.GetSpellPowerCost'],
  GetSpellTexture: ['C_Spell.GetSpellTexture'],
};
for (const [from, tos] of Object.entries(RELATED)) {
  if (referencedNames.has(from)) for (const t of tos) relatedNames.add(t);
}

function hasInClient(name, file) {
  const m = clientByFile.get(file);
  if (!m) return false;
  return name.includes('.') ? m.dotted.has(name) : m.tokens.has(name);
}

const records = [];
function buildRecord(name, { related = false } = {}) {
  const d = lookupDocs(name);
  const shim = deprecated.get(name);
  const isNs = name.includes('.');
  const base = isNs ? name.split('.')[0] : name;
  const inExe = hasInClient(name, clientFiles[0]);
  const inDll = hasInClient(name, clientFiles[1]);
  const inClient = inExe || inDll;
  const ov = overrides[name] || {};

  let kind;
  if (related) kind = 'related-api';
  else if (d) kind = 'api-function';
  else if (/^[A-Z][A-Z0-9_]+$/.test(name)) kind = 'constant';
  else if (shim) kind = 'deprecated-shim';
  else if (LUA_STDLIB.has(name) || LUA_ALIASES.has(name)) kind = 'lua-stdlib';
  else if (LIBRARY_GLOBALS.has(base) || /^Lib[A-Z]/.test(base)) kind = 'library-global';
  else if (UI_GLOBALS.has(name)) kind = 'ui-global';
  else if (inClient) kind = 'client-export-global';
  else if (writes.has(name)) kind = 'addon-global';
  else kind = 'unknown';

  const rec = {
    name,
    kind,
    namespace: isNs ? base : null,
    signature: null,
    mayReturnNil: null,
    nilEvidence: null,
    protected: null,
    protectedEvidence: null,
    deprecated: null,
    deprecatedShim: false,
    deprecatedEvidence: null,
    clientVersions: ['titan ' + REF + ' (TOC Interface 38002)'],
    clientExport: {
      wowClassicExe: inExe ? true : null,
      wowClassicLoaderDll: inDll ? true : null,
      evidence: inClient
        ? '客户端二进制字符串表出现该标识符（仅证明字符串存在，不证明 Lua 全局已导出）'
        : '客户端二进制字符串表未出现该标识符（本次扫描范围内）',
    },
    referencedAt: (reads.get(name) || []).concat(namespaced.get(name) || []),
    related: RELATED[name] || undefined,
    notes: [],
  };

  if (d) {
    rec.signature = signatureFromDoc(d);
    const nil = nilFromDoc(d);
    rec.mayReturnNil = nil.value;
    rec.nilEvidence = nil.evidence;
    const prot = protectedFromDoc(d);
    rec.protected = prot.value;
    rec.protectedEvidence = prot.evidence;
    rec.deprecated = false;
    rec.deprecatedEvidence = 'titan ' + REF + ' 生成式文档仍列出该接口，且未发现对应的 CVar 门控废弃 shim';
  } else if (shim && kind === 'constant') {
    // Deprecated constant alias (e.g. COMBATLOG_OBJECT_AFFILIATION_PARTY).
    // It is not a function; keep signature null but record the gate.
    rec.deprecatedShim = true;
    rec.deprecated = inClient ? TBD : true;
    rec.deprecatedEvidence = shim.file + ':' + shim.line +
      '；' + (shim.gated ? '整个模块由 `if not GetCVarBool("loadDeprecationFallbacks") then return; end` 门控' : '未发现 CVar 门控') +
      (inClient
        ? '；客户端二进制也出现同名标识符，关闭 CVar 后是否仍由原生导出无法仅凭静态证据确认'
        : '；客户端二进制未出现同名标识符，关闭 CVar 后该常量很可能不存在');
    rec.notes.push('旧常量别名' + (shim.alias ? '：' + shim.alias : '') + '；无参数/返回值。');
  } else if (shim) {
    const args = (shim.params || []).map(p => ({ name: p, type: TBD, nilable: TBD }));
    rec.signature = {
      args,
      returns: TBD,
      minArgs: TBD,
      maxArgs: args.length,
      evidence: SOURCE_ID + ' ' + PRODUCT + ' ' + REF + ' @ ' + commit.slice(0, 7) + ' ' + shim.file + ':' + shim.line,
    };
    if (shim.alias && lookupDocs(shim.alias)) {
      const aliasDoc = lookupDocs(shim.alias);
      rec.signature = signatureFromDoc(aliasDoc);
      const nil = nilFromDoc(aliasDoc);
      rec.mayReturnNil = nil.value;
      rec.nilEvidence = '别名指向 ' + shim.alias + '；' + nil.evidence + '（' + shim.file + ':' + shim.line + '）';
      rec.notes.push('废弃 shim 为直接别名：' + shim.alias);
    } else if (shim.alias) {
      rec.signature = {
        args: TBD,
        returns: TBD,
        minArgs: null,
        maxArgs: null,
        evidence: '废弃 shim 为直接别名 ' + shim.alias + '，但该目标不在本客户端生成式文档中（' + shim.file + ':' + shim.line + '）',
      };
      rec.mayReturnNil = TBD;
      rec.nilEvidence = '别名目标 ' + shim.alias + ' 缺少生成式签名，返回值形态待实测';
      rec.notes.push('废弃 shim 为直接别名：' + shim.alias);
    } else {
      rec.mayReturnNil = shim.returnsNil ? true : TBD;
      rec.nilEvidence = shim.returnsNil
        ? 'shim 源码显式 `return nil`（' + shim.returnEvidence + '）'
        : 'shim 源码未发现显式 return nil；返回值形态待实测';
    }
    rec.protected = TBD;
    rec.protectedEvidence = '该接口不在生成式 API 文档中，缺少 HasRestrictions/IsProtectedFunction 元数据';
    rec.deprecatedShim = true;
    rec.deprecated = inClient ? TBD : true;
    rec.deprecatedEvidence = shim.file + ':' + shim.line +
      '；' + (shim.gated ? '整个模块由 `if not GetCVarBool("loadDeprecationFallbacks") then return; end` 门控' : '未发现 CVar 门控') +
      (inClient
        ? '；客户端二进制也出现同名标识符，关闭 CVar 后是否仍由原生导出无法仅凭静态证据确认'
        : '；客户端二进制未出现同名标识符，关闭 CVar 后该全局很可能不存在');
  } else {
    rec.signature = { args: TBD, returns: TBD, minArgs: null, maxArgs: null, evidence: TBD };
    rec.mayReturnNil = TBD;
    rec.nilEvidence = TBD;
    rec.protected = TBD;
    rec.protectedEvidence = TBD;
    rec.deprecated = TBD;
    rec.deprecatedEvidence = TBD;
  }

  // Source-backed return descriptions for shims whose generated docs either
  // omit the tuple or do not describe it. These are asserted only because the
  // snapshot source spells them out; anything else stays 待实测.
  const AURA_RETURNS = '多返回值（AuraUtil.UnpackAuraData）：name, icon, applications, dispelName, duration, expirationTime, sourceUnit, isStealable, nameplateShowPersonal, spellId, canApplyAura, isBossAura, isFromPlayerOrPlayerPet, nameplateShowAll, timeMod, unpack(points)；无光环时 nil';
  const RETURN_DESCRIPTIONS = {
    UnitBuff: AURA_RETURNS,
    UnitDebuff: AURA_RETURNS,
    UnitAura: AURA_RETURNS,
    GetTalentInfo: 'name, icon, tier, column, rank, maxRank, meetsPrereq, previewRank, meetsPreviewPrereq, isExceptional, hasGoldBorder, talentID（源码 50-53 行顺序）；无 talentInfo 时 nil',
    CombatLogGetCurrentEventInfo: TBD + '（生成式文档未声明 Returns；shim 直接返回 C_CombatLog.GetCurrentEventInfo() 的全部返回值）',
  };
  if (rec.signature && RETURN_DESCRIPTIONS[name]) {
    rec.signature.returns = RETURN_DESCRIPTIONS[name];
    rec.signature.evidence += name === 'GetTalentInfo'
      ? '；返回值顺序：Deprecated_Specialization_Wrath.lua:50-53'
      : name === 'CombatLogGetCurrentEventInfo'
        ? '；返回值：Deprecated_CombatLog.lua:18'
        : '；返回值：Blizzard_FrameXMLUtil/AuraUtil.lua AuraUtil.UnpackAuraData';
  }

  // Curated evidence overrides. These must contain evidence, never guesses.
  if (ov.notes) rec.notes.push(...ov.notes);
  if (ov.protected !== undefined) {
    rec.protected = ov.protected;
    rec.protectedEvidence = ov.protectedEvidence || rec.protectedEvidence;
  }
  if (ov.protectedSuspected !== undefined) rec.protectedSuspected = ov.protectedSuspected;
  if (ov.deprecated !== undefined) {
    rec.deprecated = ov.deprecated;
    rec.deprecatedEvidence = ov.deprecatedEvidence || rec.deprecatedEvidence;
  }
  if (ov.mayReturnNil !== undefined) {
    rec.mayReturnNil = ov.mayReturnNil;
    rec.nilEvidence = ov.nilEvidence || rec.nilEvidence;
  }
  if (ov.kind) rec.kind = ov.kind;
  // Runtime verification evidence (game-client /dump), kept separate from
  // static evidence. Only fields explicitly present in overrides are copied.
  if (ov.evidence !== undefined) rec.evidence = ov.evidence;
  if (ov.runtime_verified !== undefined) rec.runtime_verified = ov.runtime_verified;

  return rec;
}

for (const name of [...referencedNames].sort()) records.push(buildRecord(name));
for (const name of [...relatedNames].sort()) if (!referencedNames.has(name)) records.push(buildRecord(name, { related: true }));

records.sort((a, b) => a.name.localeCompare(b.name));

const out = {
  meta: {
    generatedAt: new Date().toISOString(),
    purpose: 'HuaGuDuo 本地 API 事实库（只读校验用）',
    client: { product: PRODUCT, ref: REF, interface: 38002, clientDir: CLIENT_DIR },
    wowdoc: { source: SOURCE_ID, product: PRODUCT, ref: REF, commit, repository: REPO },
    sources: [
      { id: 'generated-api-docs', detail: 'wow-ui-source titan ' + REF + ' @ ' + commit + ' Interface/AddOns/Blizzard_APIDocumentationGenerated', files: docFiles.length },
      { id: 'deprecated-shims', detail: 'wow-ui-source titan ' + REF + ' @ ' + commit + ' Interface/AddOns/Blizzard_Deprecated*', files: depFiles.filter(x => x.endsWith('.lua')).length },
      { id: 'client-binary-strings', detail: clientFiles.join(' ; '), files: clientMeta },
    ],
    rules: [
      '任何参数、返回值、默认值均不推测；无证据字段一律为 "待实测"。',
      '生成式文档的 Arguments/Returns/Nilable/Default/HasRestrictions/IsProtectedFunction/MayReturnNothing 视为权威事实。',
      'Blizzard_Deprecated* 源码是废弃状态的直接证据；所有此类模块均受 CVar loadDeprecationFallbacks 门控。',
      '客户端二进制字符串只证明标识符字符串存在，不证明该 Lua 全局在运行时一定已导出；受控条件需 /dump 实测。',
      '确认 = 可由仓库文件行号、客户端源码或官方生成式文档复现；疑似 = 需要进游戏 /dump 或运行时日志确认。',
    ],
  },
  records,
};

ensureDir(OUT_DIR);
const factsPath = path.join(OUT_DIR, 'api_facts.json');
fs.writeFileSync(factsPath, JSON.stringify(out, null, 2));

// Evidence sidecar: deprecated shims.
const depOut = {
  meta: out.meta,
  shims: [...deprecated.values()].sort((a, b) => a.name.localeCompare(b.name)),
};
fs.writeFileSync(path.join(OUT_DIR, 'deprecated_shims.json'), JSON.stringify(depOut, null, 2));

// Evidence sidecar: client binary identifier presence/absence only.
// The raw string table is intentionally NOT written to disk: client files are
// local verification inputs and must not be redistributed.
const clientOut = {
  meta: out.meta,
  files: clientMeta,
  checks: records.map(r => ({
    name: r.name,
    wowClassicExe: hasInClient(r.name, clientFiles[0]) ? true : null,
    wowClassicLoaderDll: hasInClient(r.name, clientFiles[1]) ? true : null,
    note: r.clientExport ? r.clientExport.evidence : null,
  })),
};
fs.writeFileSync(path.join(OUT_DIR, 'client_binary_evidence.json'), JSON.stringify(clientOut, null, 2));

// Human-readable index.
const counts = {};
for (const r of records) counts[r.kind] = (counts[r.kind] || 0) + 1;
function apiRows(filter) {
  const rows = records.filter(filter);
  if (!rows.length) return '_无_';
  const lines = ['| API | kind | 签名/参数 | 可能返回 nil | 受保护 | 废弃 | 证据 |', '|---|---|---|---|---|---|---|'];
  for (const r of rows) {
    let sig = TBD;
    if (r.signature && Array.isArray(r.signature.args)) {
      sig = r.signature.args.map(a => a.name + (a.default ? '?' : '')).join(', ');
      if (r.signature.returns && Array.isArray(r.signature.returns)) {
        sig += ' → ' + (r.signature.returns.length ? r.signature.returns.map(x => x.name).join(', ') : '无');
      } else if (typeof r.signature.returns === 'string') {
        const s = r.signature.returns;
        sig += ' → ' + (s.length > 90 ? s.slice(0, 90) + '…' : s);
      }
    }
    const nil = r.mayReturnNil === true ? '是' : r.mayReturnNil === false ? '否' : TBD;
    const prot = r.protected === true ? '是' : r.protected === false ? '否' : TBD;
    const dep = r.deprecated === true ? '是' : r.deprecated === false ? '否' : TBD;
    const ev = (r.signature && r.signature.evidence) || TBD;
    lines.push('| `' + r.name + '` | ' + r.kind + ' | ' + sig + ' | ' + nil + ' | ' + prot + ' | ' + dep + ' | ' + String(ev).replace(/\|/g, '\\|') + ' |');
  }
  return lines.join('\n');
}

const indexMd = [
  '# HuaGuDuo API 事实库索引',
  '',
  '> 本目录是 **只读取证**，不修改任何业务代码。所有无证据字段均为 `待实测`。',
  '',
  '## 事实源',
  '',
  '- 官方生成式 API 文档：`wow-ui-source` / `titan` / `3.80.2` @ `' + commit + '`，`Interface/AddOns/Blizzard_APIDocumentationGenerated`（' + docFiles.length + ' 个文件）。',
  '- 废弃 shim：同一快照的 `Interface/AddOns/Blizzard_Deprecated*`（' + depFiles.filter(x => x.endsWith('.lua')).length + ' 个 Lua 文件），全部受 CVar `loadDeprecationFallbacks` 门控。',
  '- 客户端二进制字符串表：`WowClassic.exe`、`WowClassic_loader.dll`（只证明标识符字符串存在，不证明运行时导出）。',
  '- 项目内引用位置：`luac -l -l` 的 `GETTABUP _ENV "..."` 与源码 `C_*.Field` 扫描。',
  '',
  '## 统计',
  '',
  Object.entries(counts).map(([k, v]) => '- `' + k + '`: ' + v).join('\n'),
  '',
  '## 核心 API（有官方生成式签名）',
  '',
  apiRows(r => r.kind === 'api-function' || r.kind === 'related-api'),
  '',
  '## 废弃 shim（CVar 门控）',
  '',
  apiRows(r => r.kind === 'deprecated-shim'),
  '',
  '## 客户端字符串存在、但无生成式签名的旧全局',
  '',
  apiRows(r => r.kind === 'client-export-global'),
  '',
  '## Blizzard UI / 安全环境全局',
  '',
  apiRows(r => r.kind === 'ui-global'),
  '',
  '## 未定义 / 跨插件 / 待确认标识符',
  '',
  apiRows(r => r.kind === 'unknown'),
  '',
  '## 字段语义',
  '',
  '- `signature`：参数名/类型/是否可空/是否有默认值；来自生成式文档或废弃 shim 源码。',
  '- `mayReturnNil`：`MayReturnNothing=true`、任一返回值 `Nilable=true`，或 shim 源码显式 `return nil`。',
  '- `protected`：仅当生成式文档出现 `HasRestrictions=true` / `IsProtectedFunction=true` / `IsNotSecure=false` 时记为“是”；无标记记为“否”但不等于运行时绝对安全。',
  '- `deprecated`：仅当同一快照存在 CVar 门控 shim 时记为“是”；无 shim 且无生成式废弃标记时，旧全局记为 `待实测`。',
  '- `clientVersions`：本文档只对 `titan 3.80.2 / Interface 38002` 负责；其它客户端需重新生成。',
  '',
].join('\n');
fs.writeFileSync(path.join(OUT_DIR, 'index.md'), indexMd);

console.log('wrote', factsPath);
console.log('records:', records.length, counts);
console.log('temp:', tmp);
