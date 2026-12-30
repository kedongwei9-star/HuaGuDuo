#!/usr/bin/env node
/**
 * HuaGuDuo static API checker.
 *
 * Checks, all against docs/qa/api_factbase/api_facts.json:
 *   1. undefined globals (bytecode GETTABUP _ENV "..." + source-defined globals)
 *   2. call argument count mismatches
 *   3. protected / restricted API calls in combat
 *   4. deprecated (CVar-gated) API usage
 *   5. possibly-nil returns used without a guard
 *
 * Runtime conditions (actual CVar value, actual protected-call block) are
 * reported as 疑似/待实测, never as confirmed runtime facts.
 *
 * Usage:
 *   node tools/api_static_check.js
 *   node tools/api_static_check.js --addon . --json out.json
 *
 * Exit codes:
 *   0  静态检查完成，无 findings
 *   1  静态检查完成，存在 findings（或运行出错）
 *   3  N/A-未构建：事实库缺失；**未执行任何检查**，不得表述为"通过"或"跳过即通过"
 */
'use strict';

const fs = require('fs');
const path = require('path');
const cp = require('child_process');

const ROOT = path.resolve(__dirname, '..');
const TBD = '待实测';

function arg(name, def) {
  const i = process.argv.indexOf('--' + name);
  return i >= 0 && process.argv[i + 1] ? process.argv[i + 1] : def;
}
const ADDON = path.resolve(ROOT, arg('addon', '.'));
const FACTS_PATH = path.resolve(ROOT, arg('facts', 'docs/qa/api_factbase/api_facts.json'));
const JSON_OUT = path.resolve(ROOT, arg('json', 'docs/qa/api_audit_2026-12-07.json'));
const SKIP_LIBS = arg('skip-libs', 'true') !== 'false';

// 事实库缺失时必须显式 N/A（退出码 3），绝不打印"通过/0 findings"之类的绿色结论。
// 事实库是构建产物（.gitignore），不入库、不伪造；这里保留 --facts 入口，接入真实事实库后原路径即可用。
if (!fs.existsSync(FACTS_PATH)) {
  const rel = path.relative(ROOT, FACTS_PATH).replace(/\\/g, '/');
  console.log('N/A-未构建：缺少事实库 ' + rel);
  console.log('  未执行任何静态 API 检查；本门禁结论为 N/A（既不是通过，也不是失败）。');
  console.log('  构建入口（需要本机 WoW 安装目录 + ~/.wowdoc 的 wow-ui-source 镜像；事实库不入库）：');
  console.log('    node tools/build_api_factbase.js --client-dir "<WoW 安装目录>\\_classic_titan_"');
  console.log('    node tools/api_static_check.js            # 或 --facts <path> 指向已建好的事实库');
  process.exit(3);
}

const factsDoc = JSON.parse(fs.readFileSync(FACTS_PATH, 'utf8'));
const factByName = new Map(factsDoc.records.map(r => [r.name, r]));

// Curated overrides (same input as build_api_factbase.js). Only runtime
// findings and the report revision/backlog are consumed here.
const OVERRIDES_PATH = path.join(path.dirname(FACTS_PATH), 'overrides.json');
const overrides = fs.existsSync(OVERRIDES_PATH) ? JSON.parse(fs.readFileSync(OVERRIDES_PATH, 'utf8')) : {};

// ---------------------------------------------------------------------------
// Lua tokenizer (5.1/5.4 surface syntax; comments and strings excluded).
// ---------------------------------------------------------------------------
const KEYWORDS = new Set(('and break do else elseif end false for function goto if in local nil not or repeat return then true until while').split(' '));

function tokenizeLua(src) {
  const tokens = [];
  let i = 0, line = 1, col = 1;
  const n = src.length;
  function push(type, value, l = line, c = col) {
    tokens.push({ type, value, line: l, col: c });
  }
  function longBracket(start) {
    let j = start + 1, eq = 0;
    while (src[j] === '=') { eq++; j++; }
    if (src[j] !== '[') return null;
    const openLen = 2 + eq;
    const close = ']' + '='.repeat(eq) + ']';
    const end = src.indexOf(close, j + 1);
    if (end < 0) return { value: src.slice(j + 1), end: n };
    return { value: src.slice(j + 1, end), end: end + close.length };
  }
  while (i < n) {
    const ch = src[i];
    if (ch === '\n') { line++; col = 1; i++; continue; }
    if (ch === ' ' || ch === '\t' || ch === '\r' || ch === '\f' || ch === '\v') { i++; col++; continue; }
    // comments
    if (ch === '-' && src[i + 1] === '-') {
      const startLine = line;
      if (src[i + 2] === '[') {
        const lb = longBracket(i + 2);
        if (lb) {
          const text = src.slice(i, lb.end);
          const nl = (text.match(/\n/g) || []).length;
          line += nl;
          col = nl ? text.length - text.lastIndexOf('\n') : col + text.length;
          i = lb.end;
          continue;
        }
      }
      while (i < n && src[i] !== '\n') i++;
      continue;
    }
    // long string
    if (ch === '[') {
      const lb = longBracket(i);
      if (lb) {
        const text = src.slice(i, lb.end);
        const nl = (text.match(/\n/g) || []).length;
        push('string', lb.value, line, col);
        line += nl;
        col = nl ? text.length - text.lastIndexOf('\n') : col + text.length;
        i = lb.end;
        continue;
      }
    }
    // short string
    if (ch === '"' || ch === "'") {
      const quote = ch;
      let j = i + 1, value = '';
      while (j < n) {
        const c = src[j];
        if (c === '\\') { value += c + (src[j + 1] || ''); j += 2; continue; }
        if (c === quote) { j++; break; }
        if (c === '\n') break;
        value += c; j++;
      }
      push('string', value);
      col += j - i; i = j;
      continue;
    }
    // numbers
    if (/[0-9]/.test(ch) || (ch === '.' && /[0-9]/.test(src[i + 1] || ''))) {
      let j = i;
      if (src[j] === '0' && /[xX]/.test(src[j + 1] || '')) j += 2;
      while (j < n && /[0-9a-fA-FxX.eE+\-]/.test(src[j])) j++;
      push('number', src.slice(i, j));
      col += j - i; i = j;
      continue;
    }
    // names / keywords
    if (/[A-Za-z_]/.test(ch)) {
      let j = i + 1;
      while (j < n && /[A-Za-z0-9_]/.test(src[j])) j++;
      const word = src.slice(i, j);
      push(KEYWORDS.has(word) ? 'keyword' : 'name', word);
      col += j - i; i = j;
      continue;
    }
    // multi-char symbols
    const three = src.slice(i, i + 3);
    const two = src.slice(i, i + 2);
    if (three === '...') { push('symbol', three); i += 3; col += 3; continue; }
    if (['==', '~=', '<=', '>=', '..', '::', '//'].includes(two)) {
      push('symbol', two); i += 2; col += 2; continue;
    }
    push('symbol', ch); i++; col++;
  }
  return tokens;
}

// ---------------------------------------------------------------------------
// Global reads/writes from Lua 5.4 bytecode + a small register tracker.
// ---------------------------------------------------------------------------
function luacListing(file) {
  const r = cp.spawnSync('luac', ['-l', '-l', file], { encoding: null, maxBuffer: 128 * 1024 * 1024, windowsHide: true });
  if (r.error) throw r.error;
  if (r.status !== 0) throw new Error(r.stderr ? r.stderr.toString('latin1') : 'luac failed');
  return r.stdout.toString('latin1');
}

function parseBytecode(file) {
  const text = luacListing(file);
  const reads = [];
  const writes = [];
  let regs = {};
  for (const raw of text.split(/\r?\n/)) {
    if (/^\s*-- BYTECODE --/.test(raw)) { regs = {}; continue; }
    const m = raw.match(/^\s*\d+\s+\[(\d+)\]\s+([A-Z0-9]+)\s*(.*)$/);
    if (!m) continue;
    const line = +m[1];
    const op = m[2];
    const body = m[3];
    const semi = body.indexOf(';');
    const operands = (semi >= 0 ? body.slice(0, semi) : body).trim().split(/\s+/).filter(Boolean);
    const comment = semi >= 0 ? body.slice(semi + 1).trim() : '';
    const A = operands.length ? parseInt(operands[0], 10) : NaN;

    const invalidate = (r) => { if (!Number.isNaN(r)) regs[r] = null; };

    if (op === 'GETTABUP') {
      const cm = comment.match(/_ENV\s+"([^"]+)"/);
      if (cm) reads.push({ name: cm[1], line });
      invalidate(A);
      continue;
    }
    if (op === 'SETTABUP') {
      const cm = comment.match(/_ENV\s+"([^"]+)"/);
      if (cm) writes.push({ name: cm[1], line });
      continue;
    }
    if (op === 'GETUPVAL') {
      regs[A] = /_ENV/.test(comment) ? { env: true } : null;
      continue;
    }
    if (op === 'LOADK' || op === 'KSTR') {
      const cm = comment.match(/"([^"]*)"/);
      regs[A] = cm ? { str: cm[1] } : null;
      continue;
    }
    if (op === 'MOV') {
      const B = parseInt(operands[1], 10);
      regs[A] = regs[B] || null;
      continue;
    }
    if (op === 'SETTABLE') {
      // SETTABLE A B C  =>  R[A][R[B]] = R[C]
      const B = parseInt(operands[1], 10);
      if (regs[A] && regs[A].env && regs[B] && regs[B].str) writes.push({ name: regs[B].str, line });
      continue;
    }
    if (op === 'SELF') {
      const B = parseInt(operands[1], 10);
      regs[A] = null;
      regs[A + 1] = regs[B] || null;
      continue;
    }
    if (op === 'CALL' || op === 'CALLM' || op === 'CALLMT') {
      // Conservative: invalidate the return register area.
      for (let r = A; r < A + 24; r++) regs[r] = null;
      continue;
    }
    if (['GETFIELD', 'GETTABLE', 'TGETS', 'TGETV', 'TGETB', 'TSET', 'TSETS', 'TSETV', 'TSETB',
      'NEWTABLE', 'CLOSURE', 'ADD', 'SUB', 'MUL', 'DIV', 'IDIV', 'MOD', 'POW', 'UNM', 'NOT',
      'LEN', 'CONCAT', 'BAND', 'BOR', 'BXOR', 'SHL', 'SHR', 'BNOT', 'AND', 'OR',
      'KSHORT', 'KNUM', 'KPRI', 'KNIL', 'VARARG'].includes(op)) {
      invalidate(A);
      continue;
    }
    // Instructions without a destination register: JMP, TEST, EQ, LT, LE, RET, SETLIST, etc.
  }
  return { reads, writes, text };
}

// ---------------------------------------------------------------------------
// Walk addon Lua files.
// ---------------------------------------------------------------------------
const luaFiles = [];
const tocPath = path.join(ADDON, 'HuaGuDuo.toc');
if (fs.existsSync(tocPath)) {
  const toc = fs.readFileSync(tocPath, 'utf8').split(/\r?\n/);
  for (const l of toc) {
    const m = l.match(/^\s*([^#\s][^\r\n]*?\.lua)\s*$/);
    if (!m) continue;
    const p = path.join(ADDON, m[1].replace(/\\/g, '/'));
    if (SKIP_LIBS && /(^|[\\/])Libs[\\/]/.test(m[1].replace(/\\/g, '/'))) continue;
    if (fs.existsSync(p)) luaFiles.push(p);
  }
}
if (!luaFiles.length) {
  (function walk(dir) {
    for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
      const p = path.join(dir, e.name);
      if (e.isDirectory()) {
        if (SKIP_LIBS && e.name === 'Libs') continue;
        if (e.name === 'tools' || e.name === 'docs' || e.name === '.trae') continue;
        walk(p);
      } else if (e.name.endsWith('.lua')) luaFiles.push(p);
    }
  })(ADDON);
}
luaFiles.sort();

const rel = p => path.relative(ADDON, p).replace(/\\/g, '/');

const fileInfo = [];
for (const f of luaFiles) {
  const src = fs.readFileSync(f, 'utf8');
  const tokens = tokenizeLua(src);
  let bc;
  try { bc = parseBytecode(f); } catch (e) {
    fileInfo.push({ file: rel(f), src, tokens, syntaxError: e.message });
    continue;
  }
  const locals = new Set();
  const localRe = /\blocal\s+([A-Za-z_]\w*(?:\s*,\s*[A-Za-z_]\w*)*)/g;
  let lm;
  while ((lm = localRe.exec(src))) for (const x of lm[1].split(',')) locals.add(x.trim());
  const paramRe = /function\s*[\w.:]*\s*\(([^)]*)\)/g;
  while ((lm = paramRe.exec(src))) {
    for (const x of lm[1].split(',')) {
      const name = x.trim().replace(/^\.\.\.$/, '...');
      if (name && name !== '...') locals.add(name);
    }
  }
  const forRe = /\bfor\s+([A-Za-z_]\w*(?:\s*,\s*[A-Za-z_]\w*)*)\s+(?:in|=)/g;
  while ((lm = forRe.exec(src))) for (const x of lm[1].split(',')) locals.add(x.trim());
  fileInfo.push({ file: rel(f), src, tokens, bc, locals });
}

// Defined globals: bytecode writes + explicit _G.name writes.
const definedGlobals = new Map(); // name -> [{file,line}]
function addDef(name, file, line) {
  if (!definedGlobals.has(name)) definedGlobals.set(name, []);
  definedGlobals.get(name).push({ file, line });
}
function sourceWriteLine(fi, name, bytecodeLine) {
  const lines = fi.src.split(/\r?\n/);
  const esc = name.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  const assign = new RegExp('^\\s*' + esc + '\\s*=');
  const fn = new RegExp('^\\s*function\\s+' + esc + '\\b');
  for (let l = Math.min(bytecodeLine, lines.length); l >= Math.max(1, bytecodeLine - 96); l--) {
    if (assign.test(lines[l - 1]) || fn.test(lines[l - 1])) return l;
  }
  return bytecodeLine;
}

for (const fi of fileInfo) {
  if (fi.bc) for (const w of fi.bc.writes) addDef(w.name, fi.file, sourceWriteLine(fi, w.name, w.line));
  const lines = fi.src.split(/\r?\n/);
  lines.forEach((l, i) => {
    const m = l.match(/^\s*_G\.([A-Za-z_]\w*)\s*=/);
    if (m) addDef(m[1], fi.file, i + 1);
  });
}

// ---------------------------------------------------------------------------
// Call extraction with static argument counts.
// ---------------------------------------------------------------------------
function countArgs(tokens, openIdx) {
  let depth = 0, args = 0, saw = false, varargs = false;
  let j = openIdx + 1;
  for (; j < tokens.length; j++) {
    const t = tokens[j];
    if (t.type === 'symbol' && t.value === '(') depth++;
    else if (t.type === 'symbol' && t.value === ')') {
      if (depth === 0) break;
      depth--;
    } else if (t.type === 'symbol' && t.value === '[') depth++;
    else if (t.type === 'symbol' && t.value === ']') depth--;
    else if (t.type === 'symbol' && t.value === '{') depth++;
    else if (t.type === 'symbol' && t.value === '}') depth--;
    else if (t.type === 'symbol' && t.value === ',' && depth === 0) args++;
    else if (t.type === 'symbol' && t.value === '...' && depth === 0) varargs = true;
    if (depth === 0 && !(t.type === 'symbol' && (t.value === '(' || t.value === ')'))) saw = true;
  }
  if (!saw) return { count: 0, varargs, close: j };
  return { count: args + 1, varargs, close: j };
}

const calls = [];
for (const fi of fileInfo) {
  const t = fi.tokens;
  for (let i = 0; i < t.length; i++) {
    if (t[i].type !== 'name') continue;
    if (i > 0 && t[i - 1].type === 'symbol' && (t[i - 1].value === '.' || t[i - 1].value === ':')) continue;
    let name = t[i].value;
    let k = i;
    if ((name.startsWith('C_') || name === 'AuraUtil') && t[i + 1] && t[i + 1].value === '.' && t[i + 2] && t[i + 2].type === 'name') {
      name += '.' + t[i + 2].value;
      k = i + 2;
    }
    if (!t[k + 1] || t[k + 1].type !== 'symbol' || t[k + 1].value !== '(') continue;
    const base = name.split('.')[0];
    if (fi.locals && fi.locals.has(base)) continue;
    const a = countArgs(t, k + 1);
    calls.push({
      file: fi.file,
      line: t[i].line,
      col: t[i].col,
      name,
      args: a.count,
      varargs: a.varargs,
      closeToken: t[a.close],
      after: t[a.close + 1],
    });
  }
}

// ---------------------------------------------------------------------------
// Function/block ranges and combat guards.
// ---------------------------------------------------------------------------
function buildRanges(fi) {
  const ranges = []; // {type, startLine, endLine, name?}
  const stack = [];
  const t = fi.tokens;
  for (let i = 0; i < t.length; i++) {
    const tok = t[i];
    if (tok.type !== 'keyword') continue;
    if (['function', 'if', 'do', 'for', 'while', 'repeat'].includes(tok.value)) {
      let name = null;
      if (tok.value === 'function') {
        // function Name(...) or function obj:method(...)
        let j = i + 1;
        if (t[j] && t[j].type === 'name') {
          name = t[j].value;
          j++;
          while (t[j] && t[j].value === '.' && t[j + 1] && t[j + 1].type === 'name') { name += '.' + t[j + 1].value; j += 2; }
          if (t[j] && t[j].value === ':') { name += ':' + (t[j + 1] ? t[j + 1].value : ''); j += 2; }
        }
      }
      stack.push({ type: tok.value, startLine: tok.line, name });
    } else if (tok.value === 'end') {
      for (let s = stack.length - 1; s >= 0; s--) {
        if (stack[s].type !== 'repeat') {
          const r = stack.pop();
          ranges.push({ ...r, endLine: tok.line });
          break;
        }
      }
    } else if (tok.value === 'until') {
      for (let s = stack.length - 1; s >= 0; s--) {
        if (stack[s].type === 'repeat') {
          const r = stack.pop();
          ranges.push({ ...r, endLine: tok.line });
          break;
        }
      }
    }
  }
  while (stack.length) { const r = stack.pop(); ranges.push({ ...r, endLine: t.length ? t[t.length - 1].line : r.startLine }); }
  return ranges;
}

for (const fi of fileInfo) fi.ranges = buildRanges(fi);

function enclosingFunction(fi, line) {
  let best = null;
  for (const r of fi.ranges) {
    if (r.type === 'function' && r.startLine <= line && line <= r.endLine) {
      if (!best || r.startLine > best.startLine) best = r;
    }
  }
  return best;
}

function functionHasCombatGuard(fi, fnRange, beforeLine) {
  if (!fnRange) return false;
  const lines = fi.src.split(/\r?\n/);
  for (let l = fnRange.startLine; l <= beforeLine && l <= lines.length; l++) {
    const text = lines[l - 1] || '';
    if (/InCombatLockdown\s*\(/.test(text)) {
      const window = lines.slice(l - 1, Math.min(lines.length, l + 6)).join('\n');
      if (/\bInCombatLockdown\s*\([^)]*\)\s*(?:then|=)/.test(window) || /if\s+InCombatLockdown/.test(window)) return true;
    }
  }
  return false;
}

// Call graph for local functions (one level).
const callsByCallee = new Map();
for (const c of calls) {
  if (!callsByCallee.has(c.name)) callsByCallee.set(c.name, []);
  callsByCallee.get(c.name).push(c);
}

function callSiteGuardStatus(fi, call) {
  const fn = enclosingFunction(fi, call.line);
  if (!fn) return { status: '文件加载期（通常脱战）', guarded: true, functionName: null };
  if (functionHasCombatGuard(fi, fn, call.line)) {
    return { status: '同函数内 InCombatLockdown 守卫', guarded: true, functionName: fn.name };
  }
  // Nested closure: the guard may live in an outer function. The closure can
  // still execute later, so this is reported as guarded-but-needs-runtime-check.
  const enclosingFns = fi.ranges
    .filter(r => r.type === 'function' && r.startLine <= call.line && call.line <= r.endLine)
    .sort((a, b) => b.startLine - a.startLine);
  const outerGuarded = enclosingFns.find(r => r !== fn && functionHasCombatGuard(fi, r, call.line));
  if (outerGuarded) {
    return {
      status: '外层函数 InCombatLockdown 守卫；调用位于内层闭包，闭包执行时战斗状态需实测',
      guarded: true,
      functionName: fn.name,
      outerFunction: outerGuarded.name,
    };
  }
  if (fn.name) {
    const callers = callsByCallee.get(fn.name) || [];
    const guardedCallers = callers.filter(c => {
      if (c.file !== fi.file) return false;
      const cf = enclosingFunction(fi, c.line);
      return cf && functionHasCombatGuard(fi, cf, c.line);
    });
    if (callers.length > 0 && guardedCallers.length === callers.length) {
      return {
        status: '函数本身无守卫；全部调用方均有 InCombatLockdown 判断',
        guarded: true,
        functionName: fn.name,
        callers: callers.map(c => c.file + ':' + c.line),
      };
    }
    if (callers.length > 0) {
      return {
        status: '函数本身无守卫；部分调用方未见守卫',
        guarded: false,
        functionName: fn.name,
        callers: callers.map(c => c.file + ':' + c.line),
      };
    }
  }
  return { status: '未见战斗守卫', guarded: false, functionName: fn.name };
}

// ---------------------------------------------------------------------------
// Findings.
// ---------------------------------------------------------------------------
const findings = [];
function addFinding(f) {
  findings.push({
    id: 'F-' + String(findings.length + 1).padStart(3, '0'),
    confidence: '疑似',
    runtime: TBD,
    ...f,
  });
}

// 1) Undefined globals and read-before-write.
const knownGlobals = new Set();
for (const r of factsDoc.records) {
  if (r.kind === 'unknown' || r.kind === 'addon-global') continue;
  knownGlobals.add(r.name.split('.')[0]);
}
const LUA_EXTRA = new Set(('tinsert tremove wipe strtrim strlen strmatch strsub strfind strlower strupper format gsub min max abs ceil floor time date setfenv getfenv unpack').split(' '));
for (const x of LUA_EXTRA) knownGlobals.add(x);
knownGlobals.add('HuaGuDuo');
knownGlobals.add('HuaGuDuoDB');

const readLocations = new Map();
for (const fi of fileInfo) {
  if (!fi.bc) continue;
  for (const r of fi.bc.reads) {
    if (!readLocations.has(r.name)) readLocations.set(r.name, []);
    const arr = readLocations.get(r.name);
    if (!arr.some(x => x.file === fi.file && x.line === r.line)) arr.push({ file: fi.file, line: r.line });
  }
}
for (const [name, locs] of readLocations) {
  if (knownGlobals.has(name) || definedGlobals.has(name)) continue;
  const fact = factByName.get(name);
  const guarded = locs.some(loc => {
    const fi = fileInfo.find(x => x.file === loc.file);
    if (!fi) return false;
    const lines = fi.src.split(/\r?\n/);
    const window = lines.slice(Math.max(0, loc.line - 4), loc.line + 1).join('\n');
    const esc = name.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
    return new RegExp('\\bif\\b[^\\n]*\\b' + esc + '\\b').test(window) ||
      new RegExp('type\\s*\\(\\s*' + esc + '\\s*\\)').test(window) ||
      new RegExp('pcall\\s*\\(\\s*' + esc).test(window);
  });
  addFinding({
    category: 'undefined-global',
    severity: name === 'ActionList' || name === 'macro' || guarded ? 'P3' : 'P2',
    api: name,
    title: '未定义全局读取：' + name,
    evidence: locs.slice(0, 8).map(x => x.file + ':' + x.line).join(', ') + (locs.length > 8 ? ' …共' + locs.length + '处' : ''),
    factBasis: fact ? '事实库 kind=' + fact.kind + (fact.notes && fact.notes.length ? '；' + fact.notes[0] : '') : '事实库无记录；全仓无同名全局赋值',
    confidence: guarded ? '疑似（读取前有存在性判断）' : '确认（静态）',
    runtime: guarded ? '存在性判断成立时不会崩溃；接口是否存在待 /dump' : '静态确认；运行期是否触发取决于调用路径',
    impact: name === 'ActionList'
      ? 'APL_BMHunter.lua:437 的 findActionIndexByID 内；若该函数被调用，ipairs(nil) 立即报错。项目基线记录该函数无调用点。'
      : name === 'macro'
        ? 'Executor.lua:2652 仅作显示名回退；nil 不改变施法逻辑。'
        : guarded
          ? '跨插件/旧版全局；读取前已做存在性判断，未定义时走降级路径。'
          : '读取时若未被其它插件定义则为 nil。',
  });
}

// Read-before-write inside the same file / TOC order.
const tocOrder = new Map();
try {
  const toc = fs.readFileSync(path.join(ADDON, 'HuaGuDuo.toc'), 'utf8').split(/\r?\n/);
  let idx = 0;
  for (const l of toc) {
    const m = l.match(/^\s*([^#\s][^\r\n]*\.lua)\s*$/);
    if (m) tocOrder.set(m[1].replace(/\\/g, '/'), idx++);
  }
} catch (e) { /* no toc */ }

for (const [name, defs] of definedGlobals) {
  const reads = readLocations.get(name);
  if (!reads) continue;
  // Only same-file forward references of non-API addon globals are
  // unambiguous enough to report. Cross-file TOC order is not a reliable
  // proxy for execution order (SavedVariables, file-level event handlers).
  if (name === 'HuaGuDuoDB' || name.startsWith('HuaGuDuo') || name.startsWith('HGD_')) continue;
  const fact = factByName.get(name);
  if (fact && fact.kind !== 'addon-global' && fact.kind !== 'unknown') continue;
  const firstDef = defs.slice().sort((a, b) => a.line - b.line)[0];
  const early = reads.filter(r => r.file === firstDef.file && r.line < firstDef.line);
  if (early.length) {
    addFinding({
      category: 'read-before-write',
      severity: 'P3',
      api: name,
      title: '同文件全局读取早于写入：' + name,
      evidence: early.slice(0, 5).map(x => x.file + ':' + x.line).join(', ') + '；首次写入 ' + firstDef.file + ':' + firstDef.line,
      factBasis: '源码全局写入扫描（luac SETTABUP / _ENV SETTABLE）',
      confidence: '疑似',
      runtime: TBD,
      impact: '若读取路径在写入之前执行会得到 nil；若写入只发生在函数定义/初始化之后，则可能不触发。',
    });
  }
}

// 2) Argument count mismatches.
// Only namespaced C_* APIs are checked. Legacy globals (UnitPower, GetItemCount,
// ...) commonly accept omitted trailing arguments that the generated docs do
// not mark as Default, so checking them produces false positives. Their
// signatures are also often not present in the generated docs at all.
for (const c of calls) {
  if (!c.name.startsWith('C_') || !c.name.includes('.')) continue;
  const fact = factByName.get(c.name);
  if (!fact || !fact.signature || c.varargs) continue;
  const sig = fact.signature;
  if (typeof sig.minArgs !== 'number' || typeof sig.maxArgs !== 'number') continue;
  if (c.args < sig.minArgs) {
    addFinding({
      category: 'arg-count',
      severity: c.args === 0 ? 'P2' : 'P3',
      api: c.name,
      title: '参数个数不足：' + c.name,
      evidence: c.file + ':' + c.line + ' 调用传入 ' + c.args + ' 个参数；事实库要求至少 ' + sig.minArgs + ' 个',
      factBasis: '签名来源：' + sig.evidence,
      confidence: '疑似（生成式文档要求该参数；Lua/C 可能存在未文档化默认值）',
      runtime: 'Lua 允许省略尾部参数（值为 nil）；若 C 层有默认值则可能不报错。',
      impact: '缺参可能导致 API 读取 nil 或行为与预期不符。',
    });
  } else if (c.args > sig.maxArgs) {
    addFinding({
      category: 'arg-count',
      severity: 'P3',
      api: c.name,
      title: '参数个数过多：' + c.name,
      evidence: c.file + ':' + c.line + ' 调用传入 ' + c.args + ' 个参数；事实库最大 ' + sig.maxArgs + ' 个',
      factBasis: '签名来源：' + sig.evidence,
      confidence: '确认（静态）',
      runtime: 'Lua 会忽略多余参数，通常不报错；可能说明调用点与 API 版本不匹配。',
      impact: '多余参数被忽略；若参数顺序错位则可能产生逻辑错误。',
    });
  }
}

// 3) Deprecated (CVar-gated) API usage.
function locationsGuarded(fact) {
  if (!fact.referencedAt || !fact.referencedAt.length) return false;
  const esc = fact.name.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  return fact.referencedAt.every(loc => {
    const fi = fileInfo.find(x => x.file === loc.file);
    if (!fi) return false;
    const lines = fi.src.split(/\r?\n/);
    const window = lines.slice(Math.max(0, loc.line - 4), loc.line + 1).join('\n');
    return new RegExp('\\bif\\b[^\\n]*\\b' + esc + '\\b').test(window) ||
      new RegExp('pcall\\s*\\(\\s*' + esc).test(window) ||
      new RegExp('type\\s*\\(\\s*' + esc + '\\s*\\)').test(window);
  });
}

for (const fact of factsDoc.records) {
  if (fact.deprecated !== true) continue;
  if (!fact.referencedAt || !fact.referencedAt.length) continue;
  const locs = fact.referencedAt;
  const isConst = fact.kind === 'constant';
  const guarded = locationsGuarded(fact);
  let severity = isConst ? 'P3' : 'P2';
  if (fact.name === 'UnitBuff' || fact.name === 'UnitDebuff' || fact.name === 'GetTalentInfo') severity = 'P0';
  if (fact.name === 'CombatLogGetCurrentEventInfo') severity = 'P1';
  if (fact.name === 'UnitAura') severity = 'P2';
  if (fact.name === 'GetItemCooldown' || fact.name === 'IsEncounterInProgress') severity = 'P3';
  if (guarded && severity === 'P2') severity = 'P3';
  addFinding({
    category: isConst ? 'deprecated-constant' : 'deprecated-api',
    severity,
    api: fact.name,
    title: (isConst ? '使用门控旧常量：' : '使用废弃/门控接口：') + fact.name,
    evidence: locs.slice(0, 10).map(x => x.file + ':' + x.line).join(', ') + (locs.length > 10 ? ' …共' + locs.length + '处' : '') +
      '；存在性判断：' + (guarded ? '全部调用点有（if/pcall/type）' : '未见或部分未见'),
    factBasis: fact.deprecatedEvidence,
    confidence: '确认（静态：调用存在且接口由 CVar 门控）' + (guarded ? '；调用点有存在性判断' : ''),
    runtime: (overrides[fact.name] && overrides[fact.name].runtime) || 'CVar loadDeprecationFallbacks 的实际值待进游戏 /dump 复核',
    impact: isConst
      ? 'CVar 关闭时旧常量为 nil；位掩码比较会静默失真（不报错，但结果恒为 false/0）。'
      : fact.name === 'GetTalentInfo'
        ? 'CVar 关闭时全局为 nil；APL_FrostMage.lua:310-311 在文件加载期调用，会导致冰法文件加载失败。'
        : fact.name === 'UnitBuff' || fact.name === 'UnitDebuff'
          ? 'CVar 关闭时全局为 nil；首次光环查询 attempt to call a nil value，APL 连续报错并暂停。'
          : fact.name === 'CombatLogGetCurrentEventInfo'
            ? 'CVar 关闭时该全局为 nil；19 处战斗日志 APL 会 attempt to call a nil value。客户端二进制也未出现该标识符，需优先复核。'
            : guarded
              ? '调用点已有 if/pcall/type 存在性判断，CVar 关闭时走降级路径。'
              : 'CVar 关闭时接口不可用；需确认调用路径是否有存在性判断/兜底。',
  });
}

// 3b) CVar-gated shim exists, but the client binary also contains the name.
// This is not enough to claim the global is nil when the CVar is off.
for (const fact of factsDoc.records) {
  if (fact.deprecatedShim !== true || fact.deprecated === true) continue;
  if (fact.kind === 'constant') continue;
  if (!fact.referencedAt || !fact.referencedAt.length) continue;
  addFinding({
    category: 'deprecated-shim-conditional',
    severity: 'P3',
    api: fact.name,
    title: '存在 CVar 门控兼容 shim（客户端也导出同名标识符）：' + fact.name,
    evidence: fact.referencedAt.slice(0, 8).map(x => x.file + ':' + x.line).join(', ') + (fact.referencedAt.length > 8 ? ' …共' + fact.referencedAt.length + '处' : ''),
    factBasis: fact.deprecatedEvidence,
    confidence: '疑似（shim 受 CVar 门控；同名标识符也在客户端二进制中出现，关闭 CVar 后是否为 nil 无法仅凭静态证据确认）',
    runtime: '待进游戏 /dump 该全局与 GetCVarBool("loadDeprecationFallbacks")',
    impact: '若关闭 CVar 后该全局确实消失，调用点会 attempt to call a nil value；若有原生导出则不受影响。',
  });
}

// 4) Protected / suspected protected calls.
for (const fact of factsDoc.records) {
  if (fact.protected !== true && fact.protectedSuspected !== true) continue;
  if (!fact.referencedAt || !fact.referencedAt.length) continue;
  for (const loc of fact.referencedAt) {
    const fi = fileInfo.find(x => x.file === loc.file);
    if (!fi) continue;
    const call = calls.find(c => c.file === loc.file && c.line === loc.line && c.name === fact.name) ||
      { file: loc.file, line: loc.line, name: fact.name };
    const guard = callSiteGuardStatus(fi, call);
    addFinding({
      category: 'protected-in-combat',
      severity: guard.guarded ? 'P3' : 'P2',
      api: fact.name,
      title: '受保护/疑似受保护接口调用：' + fact.name,
      evidence: loc.file + ':' + loc.line + '；守卫判定：' + guard.status,
      factBasis: fact.protectedEvidence,
      confidence: guard.guarded ? '疑似（调用点有战斗守卫）' : '疑似（未见战斗守卫）',
      runtime: guard.guarded ? '需人工确认守卫作用域覆盖该调用' : TBD,
      impact: guard.guarded
        ? '当前静态判断有守卫；战斗内调用仍应以 ADDON_ACTION_BLOCKED 日志实测。'
        : '战斗内调用可能触发 ADDON_ACTION_BLOCKED / taint；需实测。',
    });
  }
}

// 5) Possibly-nil returns used without a guard.
// 5a. Direct chained use: API(...).field / :method / [index].
for (const c of calls) {
  const fact = factByName.get(c.name);
  if (!fact || fact.mayReturnNil !== true) continue;
  const after = c.after;
  if (after && after.type === 'symbol' && ['.', ':', '['].includes(after.value)) {
    addFinding({
      category: 'nil-risk',
      severity: 'P1',
      api: c.name,
      title: '可能为 nil 的返回值被直接索引/调用：' + c.name,
      evidence: c.file + ':' + c.line + ' 调用后直接使用 `' + after.value + '`',
      factBasis: fact.nilEvidence,
      confidence: '确认（静态：返回值可能为 nil 且未判空）',
      runtime: TBD,
      impact: 'API 返回 nil 时立即 attempt to index/call a nil value。',
    });
  }
}

// 5b. local x = API(...) then x.field / x:method / x[index] without a nearby guard.
for (const fi of fileInfo) {
  const lines = fi.src.split(/\r?\n/);
  for (const fact of factsDoc.records) {
    if (fact.mayReturnNil !== true) continue;
    const esc = fact.name.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
    const re = new RegExp('^\\s*local\\s+([A-Za-z_]\\w*(?:\\s*,\\s*[A-Za-z_]\\w*)*)\\s*=\\s*' + esc + '\\s*\\(');
    lines.forEach((line, i) => {
      const m = line.match(re);
      if (!m) return;
      // Inline fallback: `local x = API(...) or default`.
      if (/\bor\b/.test(line.slice(line.indexOf('=') + 1))) return;
      const vars = m[1].split(',').map(s => s.trim());
      for (let vi = 0; vi < vars.length; vi++) {
        const v = vars[vi];
        if (v === '_') continue;
        let guarded = false, used = null;
        for (let j = i + 1; j < Math.min(lines.length, i + 14); j++) {
          const text = lines[j];
          if (new RegExp('\\bif\\s+(?:not\\s+)?' + v + '\\b').test(text) ||
              new RegExp('\\b' + v + '\\s+(?:and|or)\\b').test(text) ||
              new RegExp('\\b' + v + '\\s*[~=]=?\\s*nil\\b').test(text) ||
              new RegExp('type\\s*\\(\\s*' + v + '\\s*\\)').test(text)) { guarded = true; break; }
          if (new RegExp('\\b' + v + '\\s*[.:\\[]').test(text)) {
            used = { line: j + 1, text: text.trim() };
            break;
          }
        }
        if (used && !guarded) {
          addFinding({
            category: 'nil-risk',
            severity: 'P2',
            api: fact.name,
            title: '可能为 nil 的局部变量未判空即索引：' + v,
            evidence: fi.file + ':' + (i + 1) + ' `local ' + m[1] + ' = ' + fact.name + '(...)`；' + fi.file + ':' + used.line + ' 使用 `' + used.text + '`',
            factBasis: fact.nilEvidence,
            confidence: '疑似（14 行内未见判空，控制流可能在他处守卫）',
            runtime: TBD,
            impact: 'API 返回 nil 时可能 attempt to index a nil value；需结合运行路径确认。',
          });
        }
      }
    });
  }
}

// 6) Global namespace leaks: bare global writes that are not part of the
// addon's documented namespace and not known API names.
const LEAK_ALLOW = /^(HuaGuDuo|HuaGuDuoDB|HGD_|LibStub$|[A-Z][A-Z0-9_]+$)/;
for (const [name, defs] of definedGlobals) {
  if (LEAK_ALLOW.test(name)) continue;
  if (knownGlobals.has(name)) continue;
  const fact = factByName.get(name);
  if (fact && fact.kind !== 'addon-global' && fact.kind !== 'unknown') continue;
  const reads = readLocations.get(name) || [];
  addFinding({
    category: 'global-leak',
    severity: reads.length ? 'P3' : 'P3',
    api: name,
    title: '全局命名空间泄漏：' + name,
    evidence: defs.slice(0, 5).map(x => x.file + ':' + x.line).join(', ') + (defs.length > 5 ? ' …共' + defs.length + '处写入' : '') +
      (reads.length ? '；读取 ' + reads.slice(0, 5).map(x => x.file + ':' + x.line).join(', ') : '；全仓无读取'),
    factBasis: 'luac SETTABUP / _ENV SETTABLE 写入扫描；该名字不是已知 API，也不是本插件命名空间',
    confidence: '确认（静态：裸全局写入）',
    runtime: '是否与其他插件冲突取决于运行环境',
    impact: '与同名全局的其它插件互相覆盖；扩大 taint 面。',
  });
}

// Sort by severity.
const sevRank = { P0: 0, P1: 1, P2: 2, P3: 3 };
findings.sort((a, b) => (sevRank[a.severity] - sevRank[b.severity]) || a.category.localeCompare(b.category) || a.title.localeCompare(b.title));

const summary = {};
for (const f of findings) summary[f.category] = (summary[f.category] || 0) + 1;
const bySeverity = {};
for (const f of findings) bySeverity[f.severity] = (bySeverity[f.severity] || 0) + 1;

const out = {
  meta: {
    generatedAt: new Date().toISOString(),
    addon: ADDON,
    facts: path.relative(ROOT, FACTS_PATH).replace(/\\/g, '/'),
    factbaseMeta: factsDoc.meta,
    luaFiles: luaFiles.map(rel),
    summary,
    bySeverity,
    notes: [
      '确认（静态）表示可由仓库文件行号、官方生成式文档或 wowdoc 快照源码复现；不等于运行时一定触发。',
      '受保护/战斗限制、CVar 实际值、nil 运行路径等需要进游戏 /dump 或日志实测，标注为 疑似/待实测。',
      '参数个数检查只覆盖能静态计数且事实库有签名的调用；... 与动态调用跳过。',
    ],
    ...(overrides._revision ? { revision: overrides._revision } : {}),
  },
  findings,
  ...(overrides._backlog ? { backlog: overrides._backlog } : {}),
};
fs.mkdirSync(path.dirname(JSON_OUT), { recursive: true });
fs.writeFileSync(JSON_OUT, JSON.stringify(out, null, 2));
console.log('files:', luaFiles.length, 'calls:', calls.length, 'findings:', findings.length, bySeverity);
console.log('wrote', JSON_OUT);
