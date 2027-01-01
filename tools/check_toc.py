#!/usr/bin/env python3
"""多 TOC 一致性校验（M5 门禁）。

校验对象：HuaGuDuo.toc（兜底超集）+ HuaGuDuo_Vanilla/_TBC/_Wrath/_Mists.toc。

规则（全部来自 UNIFY_SINGLE_PACKAGE.md §6 与发布运维规范）：
  1. 编码：UTF-8 无 BOM、LF 换行（客户端按字节逐行解析，CRLF 会让最后一行带 \\r）；
  2. `## Interface`：四个 flavor TOC 各写本端单值，兜底 TOC 写逗号四值 11509,20506,38002,50504；
  3. `## Version`：五个 TOC 完全一致，且为纯点分数字；
  4. 必备头字段：Interface/Title/Notes/Author/Version/SavedVariables/IconTexture/OptionalDeps；
  5. 加载清单：每条路径用反斜杠、目标文件必须存在、同一 TOC 不得重复登记；
  6. 一一对应：运行目录（Core/APL/UI/Data/Media/Libs）里的每个文件都必须被兜底 TOC 登记，
     且被**恰好一个** flavor TOC 登记（本端池）；反之 TOC 里不得登记磁盘上不存在的文件；
  7. 共享段一致：四个 flavor TOC 去掉 APL 池段后，逐行完全相同，且与兜底 TOC 的共享段同序；
  8. 顺序不变量：Compat 第一个、APLEnv 紧随、Loader/Importer 在所有 APL 数据之后、Executor 先于 UI。

用法：python3 tools/check_toc.py [--root .] [--quiet]
退出码：0 通过；1 校验失败；2 结构缺失（TOC/目录不存在）。
"""
import argparse
import os
import re
import sys

BASE_TOC = 'HuaGuDuo.toc'
# flavor 后缀 -> (Interface, APL 池目录, 方案 §6.1 的 flavor 名)
FLAVORS = [
    ('Vanilla', '11509', 'vanilla'),
    ('TBC', '20506', 'tbc'),
    ('Wrath', '38002', 'titan'),
    ('Mists', '50504', 'mop'),
]
BASE_INTERFACE = '11509,20506,38002,50504'
RUNTIME_DIRS = ['Core', 'APL', 'UI', 'Data', 'Media', 'Libs']
REQUIRED_KEYS = ['Interface', 'Title', 'Notes', 'Author', 'Version',
                 'SavedVariables', 'IconTexture', 'OptionalDeps']
ENTRY_RE = re.compile(r'^APL\\(titan|mop|tbc|vanilla)\\', re.I)
VERSION_RE = re.compile(r'^\d+(\.\d+)+$')
# [2026-12-31 语音/朗读下线] 随包音频与语音模块已整体移除：运行目录里出现下列任何形态都判失败
#   · 音频文件（.mp3/.ogg/.wav）：语音功能的随包素材，主包不再分发任何音频；
#   · TOC 行或 .lua 源码里的语音模块引用（Data\VoiceIndex.lua / UI\Voice.lua / HuaGuDuo.Voice）。
AUDIO_RE = re.compile(r'\.(mp3|ogg|wav)$', re.I)
VOICE_TOKEN_RE = re.compile(r'(VoiceIndex|UI[\\/]Voice\.lua|Media[\\/]Voice|HuaGuDuo\.Voice\b)', re.I)

errors = []
notes = []

# [2026-12-29 M6 预检修复] 旧版存档迁移依赖的"历史 SavedVariables"。
# 规则：只要代码里还在读这个全局，TOC 就必须声明它（独立一行，不与其他名字逗号合并），
# 否则游戏不会回填该全局，迁移分支恒不触发（M0 基线 Vanilla TOC 就是这么写的）。
# 为什么只要求兜底 + Vanilla：LianYunDB 是经典旧世时代的旧插件存档，TBC/MoP/Wrath 从来没有过，
# 不存在迁移来源；兜底 TOC 覆盖"未识别 flavor"的环境，所以也要声明。
LEGACY_SV = {
    'LianYunDB': {
        'tocs': ('HuaGuDuo.toc', 'HuaGuDuo_Vanilla.toc'),
        'why': '经典旧世旧存档迁移（UI/UI.lua 的 VARIABLES_LOADED 分支）',
    },
}


def err(msg):
    errors.append(msg)


def parse_toc(path):
    """返回 (meta, entries)。entries 是去注释后的加载行，保持原顺序。"""
    with open(path, 'rb') as f:
        raw = f.read()
    if raw[:3] == b'\xef\xbb\xbf':
        err('%s: 含 UTF-8 BOM（客户端加载器会跳过该 TOC）' % os.path.basename(path))
        raw = raw[3:]
    if b'\r' in raw:
        err('%s: 含 CR 换行（应统一 LF）' % os.path.basename(path))
    try:
        text = raw.decode('utf-8')
    except UnicodeDecodeError as exc:
        err('%s: 非 UTF-8 编码 (%s)' % (os.path.basename(path), exc))
        return {}, []
    meta, entries = {}, []
    for lineno, line in enumerate(text.split('\n'), 1):
        s = line.strip()
        if not s:
            continue
        if s.startswith('##'):
            body = s[2:]
            if ':' in body:
                k, v = body.split(':', 1)
                meta[k.strip()] = v.strip()
            continue
        if s.startswith('#'):
            continue
        entries.append(s)
    return meta, entries


def list_runtime_files(root):
    out = set()
    for d in RUNTIME_DIRS:
        base = os.path.join(root, d)
        if not os.path.isdir(base):
            err('运行目录缺失: %s/' % d)
            continue
        for dirpath, dirnames, filenames in os.walk(base):
            dirnames[:] = sorted(x for x in dirnames if x not in ('.git',))
            for name in sorted(filenames):
                rel = os.path.relpath(os.path.join(dirpath, name), root)
                out.add(rel.replace(os.sep, '\\'))
    return out


def saved_vars(root, fn):
    """返回 [(值, 行号)]：保留重复行，用于"独立成行 / 不逗号合并"的判定。"""
    out = []
    path = os.path.join(root, fn)
    if not os.path.isfile(path):
        return out
    with open(path, 'rb') as f:
        raw = f.read()
    for lineno, line in enumerate(raw.decode('utf-8', 'replace').split('\n'), 1):
        s = line.strip()
        if s.lower().startswith('## savedvariables:'):
            out.append((s.split(':', 1)[1].strip(), lineno))
    return out


def legacy_sv_references(root):
    """扫运行目录的 .lua（跳过纯注释行），返回 {历史SV名: 'file:line', ...}。"""
    hits = {}
    for d in RUNTIME_DIRS:
        base = os.path.join(root, d)
        if not os.path.isdir(base):
            continue
        for dirpath, dirnames, filenames in os.walk(base):
            dirnames[:] = sorted(dirnames)
            for name in sorted(filenames):
                if not name.endswith('.lua'):
                    continue
                full = os.path.join(dirpath, name)
                rel = os.path.relpath(full, root).replace(os.sep, '/')
                try:
                    text = open(full, encoding='utf-8', errors='replace').read()
                except OSError:
                    continue
                for lineno, line in enumerate(text.split('\n'), 1):
                    if line.lstrip().startswith('--'):
                        continue
                    for sv in LEGACY_SV:
                        if re.search(r'\b%s\b' % sv, line):
                            hits.setdefault(sv, '%s:%d' % (rel, lineno))
    return hits


def check(root, quiet=False):
    if not os.path.isfile(os.path.join(root, BASE_TOC)):
        print('缺少 %s' % BASE_TOC)
        return 2
    missing = [f[0] for f in FLAVORS if not os.path.isfile(os.path.join(root, 'HuaGuDuo_%s.toc' % f[0]))]
    if missing:
        print('缺少 flavor TOC: %s' % ', '.join(missing))
        return 2

    # ---- 逐个解析 + 头字段/Interface/版本
    tocs = {}
    for name, iface, pool in FLAVORS:
        fn = 'HuaGuDuo_%s.toc' % name
        meta, entries = parse_toc(os.path.join(root, fn))
        tocs[name] = (meta, entries, iface, pool, fn)
        for k in REQUIRED_KEYS:
            if k not in meta:
                err('%s: 缺头字段 ## %s' % (fn, k))
        if meta.get('Interface') != iface:
            err('%s: ## Interface = %r，期望 %r' % (fn, meta.get('Interface'), iface))
        v = meta.get('Version', '')
        if not VERSION_RE.match(v):
            err('%s: ## Version = %r 不是纯点分数字' % (fn, v))
        if meta.get('X-HGD-APLPool') != pool:
            err('%s: ## X-HGD-APLPool = %r，期望 %r（TOC 与 APL 池必须对应）'
                % (fn, meta.get('X-HGD-APLPool'), pool))
        icon = meta.get('IconTexture', '')
        if not icon.lower().startswith('interface\\addons\\huaguduo\\'):
            err('%s: ## IconTexture 不在插件目录内: %r' % (fn, icon))

    bmeta, bentries = parse_toc(os.path.join(root, BASE_TOC))
    for k in REQUIRED_KEYS:
        if k not in bmeta:
            err('%s: 缺头字段 ## %s' % (BASE_TOC, k))
    if bmeta.get('Interface') != BASE_INTERFACE:
        err('%s: ## Interface = %r，期望兜底逗号四值 %r'
            % (BASE_TOC, bmeta.get('Interface'), BASE_INTERFACE))
    if not VERSION_RE.match(bmeta.get('Version', '')):
        err('%s: ## Version = %r 不是纯点分数字' % (BASE_TOC, bmeta.get('Version')))

    versions = {bmeta.get('Version')} | {t[0].get('Version') for t in tocs.values()}
    if len(versions) != 1:
        err('五个 TOC 的 Version 不一致: %s' % sorted(str(v) for v in versions))

    # ---- 路径存在性 / 重复登记
    runtime = list_runtime_files(root)
    for fn, entries in [(BASE_TOC, bentries)] + [(t[4], t[1]) for t in tocs.values()]:
        seen = set()
        for e in entries:
            if '\\' not in e and '/' in e:
                err('%s: 路径分隔符应为反斜杠: %s' % (fn, e))
            if e in seen:
                err('%s: 重复登记 %s' % (fn, e))
            seen.add(e)
            rel = e.replace('\\', os.sep)
            if not os.path.isfile(os.path.join(root, rel)):
                err('%s: 登记了不存在的文件 %s' % (fn, e))

    # ---- 共享段 / 池段切分
    def split(entries):
        pre, pool, post = [], [], []
        phase = 'pre'
        for e in entries:
            if ENTRY_RE.match(e):
                phase = 'pool'
                pool.append(e)
            elif phase == 'pre':
                pre.append(e)
            else:
                post.append(e)
        return pre, pool, post

    bpre, bpool, bpost = split(bentries)
    if len(bpool) != len(bentries) - len(bpre) - len(bpost):
        err('%s: 池段不连续（APL 池与共享段交叉）' % BASE_TOC)

    pool_by_flavor = {}
    for name, iface, pool in FLAVORS:
        meta, entries, _, _, fn = tocs[name]
        pre, owns, post = split(entries)
        pool_by_flavor[name] = (pre, owns, post)
        if pre != bpre:
            diff = [x for x in pre if x not in bpre] or [x for x in bpre if x not in pre]
            err('%s: 共享段(池之前)与兜底 TOC 不一致: %s' % (fn, diff[:3]))
        if post != bpost:
            diff = [x for x in post if x not in bpost] or [x for x in bpost if x not in post]
            err('%s: 共享段(池之后)与兜底 TOC 不一致: %s' % (fn, diff[:3]))
        # 池段必须恰好等于本端 APL/<pool>/ 目录
        want = sorted(x for x in runtime if ENTRY_RE.match(x) and ENTRY_RE.match(x).group(1).lower() == pool)
        got = sorted(owns)
        if got != want:
            err('%s: APL 池段与 APL\\%s\\ 目录不一一对应（多 %s / 少 %s）'
                % (fn, pool, sorted(set(got) - set(want))[:3], sorted(set(want) - set(got))[:3]))
        # 不得夹带别的端的池
        for e in owns:
            if ENTRY_RE.match(e).group(1).lower() != pool:
                err('%s: 夹带了别的 flavor 的 APL 文件 %s' % (fn, e))

    # ---- 一一对应（只针对可加载的 .lua；贴图/Libs 内的 LICENSE 属素材，由路径引用，不进 TOC）
    runtime_lua = {e for e in runtime if e.lower().endswith('.lua')}
    runtime_asset = runtime - runtime_lua
    # ---- 素材目录卫生（2026-12-31 语音/朗读下线）：
    #   随包音频（Media/Voice 下约 4851 个 mp3）与语音索引/播放器已整体删除，主包不再分发音频；
    #   运行目录内出现 .mp3/.ogg/.wav 一律判失败（语音残留）。
    #   Media 下只允许贴图/字体；不得出现文件名带 skin/theme 的主题/皮肤专用资源（主题系统已下架）。
    for rel in sorted(runtime_asset):
        low = rel.lower().replace(chr(92), '/')
        if AUDIO_RE.search(low):
            err('运行目录内出现音频文件（语音功能已移除）: %s' % rel)
        elif low.startswith('media/'):
            if not (low.endswith('.tga') or low.endswith('.blp') or low.endswith('.ttf')):
                err('Media 下出现非素材文件: %s' % rel)
        if ('skin' in low or 'theme' in low) and not low.startswith('libs/'):
            err('出现主题/皮肤专用资源文件: %s' % rel)

    # ---- 语音模块引用卫生（负向对照的落点）：
    #   给任何一个 TOC 加回一行音频/语音模块，或在业务源码里写回 HuaGuDuo.Voice，都必须失败。
    for fn, entries in [(BASE_TOC, bentries)] + [(t[4], t[1]) for t in tocs.values()]:
        for e in entries:
            if VOICE_TOKEN_RE.search(e):
                err('%s: 仍登记语音模块/音频（功能已移除）: %s' % (fn, e))
    for rel in sorted(runtime_lua):
        path = os.path.join(root, rel.replace('\\', os.sep))
        try:
            text = open(path, encoding='utf-8', errors='replace').read()
        except OSError:
            continue
        for lineno, line in enumerate(text.split('\n'), 1):
            if line.lstrip().startswith('--'):
                continue
            if VOICE_TOKEN_RE.search(line):
                err('%s:%d: 仍引用语音模块（功能已移除）' % (rel.replace('\\', '/'), lineno))
                break

    base_only = runtime_lua - set(bentries)
    if base_only:
        err('%s 漏登记运行文件 %d 个: %s' % (BASE_TOC, len(base_only), sorted(base_only)[:5]))
    extra = set(bentries) - runtime_lua
    if extra:
        err('%s 登记了非 .lua 运行文件 %s' % (BASE_TOC, sorted(extra)[:5]))

    # 共享文件必须被四个 flavor TOC 都登记；APL 池文件必须只被本端那一个登记
    owners = {}
    for name, iface, pool in FLAVORS:
        for e in tocs[name][1]:
            owners.setdefault(e, []).append(name)
    no_owner = [e for e in runtime_lua if e not in owners]
    if no_owner:
        err('有 %d 个运行文件未被任何 flavor TOC 登记: %s' % (len(no_owner), sorted(no_owner)[:5]))
    bad_share = {e: o for e, o in owners.items() if not ENTRY_RE.match(e) and len(o) != len(FLAVORS)}
    if bad_share:
        err('共享文件未在全部四个 flavor TOC 中登记: %s' % sorted(bad_share.items())[:3])
    bad_pool = {e: o for e, o in owners.items() if ENTRY_RE.match(e) and len(o) != 1}
    if bad_pool:
        err('APL 池文件被多个 flavor TOC 重复登记: %s' % sorted(bad_pool.items())[:3])

    # ---- 顺序不变量
    def order_of(entries, pattern):
        for i, e in enumerate(entries):
            if re.search(pattern, e):
                return i
        return -1

    for fn, entries in [(BASE_TOC, bentries)] + [(t[4], t[1]) for t in tocs.values()]:
        i_compat = order_of(entries, r'^Core\\Compat\.lua$')
        i_env = order_of(entries, r'^Core\\APLEnv\.lua$')
        i_loader = order_of(entries, r'^APL\\APL_Loader\.lua$')
        i_import = order_of(entries, r'^APL\\APL_Importer\.lua$')
        i_exec = order_of(entries, r'^Core\\Executor\.lua$')
        i_ui = order_of(entries, r'^UI\\UI\.lua$')
        last_pool = max([i for i, e in enumerate(entries) if ENTRY_RE.match(e)] or [-1])
        if i_compat != 0:
            err('%s: Core\\Compat.lua 必须是第 1 个加载项（实际序号 %d）' % (fn, i_compat + 1))
        if not (0 <= i_compat < i_env):
            err('%s: Core\\APLEnv.lua 必须紧跟 Compat 之后' % fn)
        if last_pool >= 0 and not (i_loader > last_pool and i_import > last_pool):
            err('%s: APL_Loader/APL_Importer 必须在全部 APL 数据之后' % fn)
        if not (i_exec > last_pool):
            err('%s: Core\\Executor.lua 必须在 APL 数据之后' % fn)
        if not (i_ui > i_exec):
            err('%s: UI\\UI.lua 必须在 Executor 之后' % fn)
        # [2026-12-30 M6 事件: 治疗一键驱散] 决策层钩子要能按名取到模块, 且必须在 UI 之前
        # (UI 设置页加载期就要调用 Dispel.Sync/Status)。
        i_dispel = order_of(entries, r'^Core\\Dispel\.lua$')
        if i_dispel < 0:
            err('%s: 缺 Core\\Dispel.lua（M6 治疗一键驱散）' % fn)
        else:
            if not (i_exec < i_dispel):
                err('%s: Core\\Dispel.lua 必须在 Core\\Executor.lua 之后' % fn)
            if not (i_dispel < i_ui):
                err('%s: Core\\Dispel.lua 必须在 UI\\UI.lua 之前' % fn)
        # [2026-12-30 M6 阶段1] HUD 数据层/调度层先于 UI.lua：
        # UI.lua 在加载期就要把已有 HUD 元素注册进 HudManager，且 HudManager 依赖 HudData。
        i_hdata = order_of(entries, r'^Core\\HudData\.lua$')
        i_hman = order_of(entries, r'^UI\\HudManager\.lua$')
        if i_hdata < 0 or i_hman < 0:
            err('%s: 缺 Core\\HudData.lua 或 UI\\HudManager.lua（M6 阶段1 HUD 调度层）' % fn)
        else:
            if not (i_exec < i_hdata):
                err('%s: Core\\HudData.lua 必须在 Executor 之后' % fn)
            if not (i_hdata < i_hman):
                err('%s: UI\\HudManager.lua 必须在 Core\\HudData.lua 之后' % fn)
            if not (i_hman < i_ui):
                err('%s: UI\\UI.lua 必须在 UI\\HudManager.lua 之后' % fn)

    # ---- 历史 SavedVariables：代码还在读 → TOC 必须独立声明（M6 预检缺陷的回归防线）
    refs = legacy_sv_references(root)
    for sv, spec in LEGACY_SV.items():
        where = refs.get(sv)
        if not where:
            notes.append('%s 已无代码引用（可从 LEGACY_SV 与 TOC 移除）' % sv)
            continue
        for fn in spec['tocs']:
            lines = saved_vars(root, fn)
            values = [v for v, _ in lines]
            listed = [v for v in values if sv in [x.strip() for x in v.split(',')]]
            if not listed:
                err('%s: 代码仍在读全局 %s（%s，%s），但 TOC 未声明 ## SavedVariables: %s'
                    % (fn, sv, where, spec['why'], sv))
            elif listed[0].strip() != sv:
                err('%s: %s 必须独立成一行 ## SavedVariables: %s，不得与其它名字逗号合并（当前 %r）'
                    % (fn, sv, sv, listed[0]))
            elif values.count(sv) > 1:
                err('%s: ## SavedVariables: %s 重复声明' % (fn, sv))

    # ---- 摘要
    if not quiet:
        print('多 TOC 校验：%s + %d 个 flavor TOC' % (BASE_TOC, len(FLAVORS)))
        print('  运行文件总数：%d（Core/APL/UI/Data/Media/Libs）' % len(runtime))
        print('  %-8s %-8s %-8s %-6s %s' % ('TOC', 'Interface', 'APL池', '文件', '版本'))
        for name, iface, pool in FLAVORS:
            print('  %-8s %-8s %-8s %-6d %s'
                  % (name, iface, pool, len(tocs[name][1]), tocs[name][0].get('Version')))
        print('  %-8s %-8s %-8s %-6d %s'
              % ('兜底', bmeta.get('Interface'), 'all', len(bentries), bmeta.get('Version')))
        for n in notes:
            print('  ' + n)
    if errors:
        print('  校验失败 %d 项：' % len(errors))
        for e in errors:
            print('    - ' + e)
        return 1
    if not quiet:
        print('  结果：通过（无缺失、无多余、无重复、共享段逐行一致）')
    return 0


def main(argv):
    ap = argparse.ArgumentParser()
    ap.add_argument('--root', default=os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    ap.add_argument('--quiet', action='store_true')
    a = ap.parse_args(argv[1:])
    return check(os.path.abspath(a.root), a.quiet)


if __name__ == '__main__':
    sys.exit(main(sys.argv))
