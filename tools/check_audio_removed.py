#!/usr/bin/env python3
"""语音/朗读功能下线校验 + 负向对照（refactor/remove-voice 门禁）。

背景：2026-12-31 按任务书彻底移除「技能朗读/语音播报」，保留 HUD、设置面板与其它功能。
本脚本是这次移除的专用门禁，与 tools/check_toc.py 的通用规则互补：

正向（默认）：
  1) 运行目录内不得有任何音频文件（mp3/ogg/wav）；
  2) Data/VoiceIndex.lua、UI/Voice.lua 必须不存在；
  3) 五个 TOC 都不得登记语音模块/音频；
  4) 运行期 .lua（Core/APL/UI/Data）不得引用 HuaGuDuo.Voice / VoiceIndex / Media\\Voice；
  5) 设置键注册表不得再登记 tts 开头的键；
  6) 六页->五页：UI/Settings6.lua 必须声明 5 页且没有语音页/语音下拉/试听入口；
  7) 关键字全域扫描：voice|tts|mp3|朗读|试听|音色|语音|播报|口播|音频，
     运行期零容忍；文档/门禁实现只允许出现在 TOKEN_EXCEPTIONS 登记过的文件（全部不进包）。

负向对照（--negative <case>，故意把语音加回来，断言校验必须失败）：
  toc-audio-line   往兜底 TOC 加回一行 Data\\VoiceIndex.lua
  toc-voice-module 往 Wrath TOC 加回一行 UI\\Voice.lua
  audio-file       往 Media/ 放一个 .mp3
  voice-ref        往 UI/UI.lua 写回 HuaGuDuo.Voice 引用
  tts-key          往设置键注册表加回 ttsEnabled
  keyword-runtime  往 UI/UI.lua 写一句「播放语音播报」
  keyword-undoc    新建一份提到「音频」的未登记文档

用法：
  python3 tools/check_audio_removed.py                     # 正向校验（0 通过 / 1 失败）
  python3 tools/check_audio_removed.py --negative all      # 逐个负向对照
  python3 tools/check_audio_removed.py --negative toc-audio-line
"""
import argparse
import os
import re
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
TOCS = ['HuaGuDuo.toc', 'HuaGuDuo_Vanilla.toc', 'HuaGuDuo_TBC.toc',
        'HuaGuDuo_Wrath.toc', 'HuaGuDuo_Mists.toc']
RUNTIME_DIRS = ['Core', 'APL', 'UI', 'Data', 'Media', 'Libs']
AUDIO_RE = re.compile(r'\.(mp3|ogg|wav)$', re.I)
TOC_BAD_RE = re.compile(r'(VoiceIndex|Voice\.lua|Voice[/\\])', re.I)
SRC_BAD_RE = re.compile(r'(VoiceIndex|UI[/\\]Voice\.lua|Media[/\\]Voice|HuaGuDuo\.Voice\b)', re.I)
TTS_KEY_RE = re.compile(r'key\s*=\s*"tts[A-Za-z]*"')
S6_BAD_RE = re.compile(r'(voiceMenu|previewCurrent|buildVoicePage|ttsVoice)')
# [2026-12-31 P3] 关键字补中文四词: 英文关键字只能抓代码标识符, 抓不到"语音/播报/口播/音频"这类自然语言残留。
# 运行期(Core/APL/UI/Data/TOC)零容忍; 仓库内的文档/门禁实现只允许出现在下面登记过的文件里。
TOKENS = ('voice', 'tts', 'mp3', '朗读', '试听', '音色', '语音', '播报', '口播', '音频')
TOKEN_RE = re.compile('|'.join(TOKENS), re.I)
TEXT_EXT = ('.lua', '.toc', '.md', '.py', '.sh', '.js', '.txt', '.json')
# 例外登记: 路径 -> 为什么必须保留(全部不进包; 包内由 package.py 独立断言为 0)
TOKEN_EXCEPTIONS = {
    'tools/check_audio_removed.py': '本门禁实现: 必须写出关键字才能断言其不存在',
    'tools/check_toc.py': '打包/素材卫生规则里对已下线素材的显式禁止',
    'tools/package.py': '包内零媒体/零模块的校验与提示文案',
    'tools/gates.sh': '门禁分组名与用例注释',
    'tools/ui_smoke.lua': '冒烟负向断言(已删命令/关键词零命中/五页面板)',
    'contracts/ui_api.md': '「已下线」契约条目: 对外声明不存在, 属规范文本',
    'DEVELOPMENT.md': '开发规则: 主包零媒体的红线描述',
    'AUDIT_REPORT.md': '历史审计快照: 记录当轮门禁读数',
    'MERGE_NOTES.md': '历史合并记录: 记录当轮工具与门禁读数',
    'docs/release/compatibility-matrix.md': '各轮读数与历史差值来源',
    'docs/release/m6-release-notes.md': '分支名与当轮发布读数',
    'docs/release/m5-rollback-drill.md': '历史回退演练表: 记录 4.9.0 回退会丢什么',
    'docs/design/m6-fix-c029de1.md': '历史设计记录: 该轮修复条目',
    'docs/design/rfc-r1-frozen-apl-2026-12-30.md': '历史评审: A3 音频索引条目',
    'docs/qa/apl-data-audit-5.0.0.md': '历史审计: 5.0.0 当轮素材读数',
    'docs/qa/integration-5.0.0-fixes/QA-REPORT-integration-5.0.0-fixes.md': '历史质检报告',
    'docs/qa/integration-5.0.0-fixes/evidence/gate-package.txt': '门禁输出原样快照',
    'docs/qa/integration-5.0.0-fixes/evidence-rerun/gate-package.txt': '门禁输出原样快照',
    'docs/qa/integration-5.0.0-fixes/evidence-rerun/candidate-package.txt': '门禁输出原样快照',
}

problems = []


def bad(msg):
    problems.append(msg)


def runtime_lua_files(root):
    for d in RUNTIME_DIRS:
        base = os.path.join(root, d)
        if not os.path.isdir(base):
            continue
        for dirpath, dirnames, filenames in os.walk(base):
            dirnames[:] = sorted(x for x in dirnames if x != '.git')
            for name in sorted(filenames):
                if name.endswith('.lua'):
                    yield os.path.join(dirpath, name)


def check(root):
    del problems[:]
    # 1) 音频文件
    for d in RUNTIME_DIRS:
        base = os.path.join(root, d)
        for dirpath, dirnames, filenames in os.walk(base):
            dirnames[:] = sorted(x for x in dirnames if x != '.git')
            for name in sorted(filenames):
                if AUDIO_RE.search(name):
                    bad('运行目录内仍有音频: %s' % os.path.relpath(os.path.join(dirpath, name), root))
    # 2) 已删文件
    for rel in ('Data/VoiceIndex.lua', 'UI/Voice.lua'):
        if os.path.isfile(os.path.join(root, rel)):
            bad('语音文件仍在: %s' % rel)
    audio_dir = os.path.join(root, 'Media', 'Voice')
    if os.path.isdir(audio_dir):
        bad('音频目录仍在: Media/Voice/')
    # 3) TOC
    for t in TOCS:
        p = os.path.join(root, t)
        if not os.path.isfile(p):
            bad('缺 TOC: %s' % t)
            continue
        for lineno, line in enumerate(open(p, encoding='utf-8', errors='replace').read().split('\n'), 1):
            s = line.strip()
            if not s or s.startswith('#'):
                continue
            if TOC_BAD_RE.search(s):
                bad('%s:%d 仍登记语音模块/音频: %s' % (t, lineno, s))
    # 4) 运行期源码引用
    for path in runtime_lua_files(root):
        rel = os.path.relpath(path, root).replace(os.sep, '/')
        for lineno, line in enumerate(open(path, encoding='utf-8', errors='replace').read().split('\n'), 1):
            if line.lstrip().startswith('--'):
                continue
            if SRC_BAD_RE.search(line):
                bad('%s:%d 仍引用语音模块' % (rel, lineno))
                break
    # 5) 设置键注册表
    ui = os.path.join(root, 'UI', 'UI.lua')
    if os.path.isfile(ui):
        text = open(ui, encoding='utf-8', errors='replace').read()
        for m in TTS_KEY_RE.finditer(text):
            bad('设置键注册表仍有朗读键: %s' % m.group(0))
        if 'SETTINGS.volumeLabel' in text or 'SETTINGS.scopeOrder' in text:
            bad('SETTINGS 仍派生音色/朗读范围元数据')
    # 6) 五页面板
    s6 = os.path.join(root, 'UI', 'Settings6.lua')
    if os.path.isfile(s6):
        text = open(s6, encoding='utf-8', errors='replace').read()
        if 'pages = 5,' not in text:
            bad('UI/Settings6.lua 未声明五页（pages = 5）')
        for m in S6_BAD_RE.finditer(text):
            bad('UI/Settings6.lua 仍有语音控件/入口: %s' % m.group(0))
    # 7) 关键字全域扫描(含中文四词): 运行期零容忍, 文档只允许登记过的文件
    hits = {}
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = sorted(d for d in dirnames if d not in ('.git', '__pycache__', 'dist'))
        for name in sorted(filenames):
            if not name.lower().endswith(TEXT_EXT):
                continue
            path = os.path.join(dirpath, name)
            rel = os.path.relpath(path, root).replace(os.sep, '/')
            if rel.lower().startswith('media/'):
                continue
            try:
                text = open(path, encoding='utf-8', errors='replace').read()
            except OSError:
                continue
            n = len(TOKEN_RE.findall(text))
            if not n:
                continue
            hits[rel] = n
            if rel in TOKEN_EXCEPTIONS:
                continue
            bad('%s: 命中已下线功能关键字 %d 处（未登记例外）' % (rel, n))
    for rel in TOKEN_EXCEPTIONS:
        if rel not in hits:
            bad('例外登记已失效（文件不存在或无命中）: %s' % rel)
    check.registered = hits
    return not problems


def copy_tree(dst):
    for name in os.listdir(ROOT):
        if name in ('.git', 'dist', '__pycache__'):
            continue
        src = os.path.join(ROOT, name)
        if os.path.isdir(src):
            shutil.copytree(src, os.path.join(dst, name),
                            ignore=shutil.ignore_patterns('__pycache__'))
        else:
            shutil.copy2(src, os.path.join(dst, name))


def run_toc_check(root):
    return subprocess.run([sys.executable, os.path.join(ROOT, 'tools', 'check_toc.py'),
                           '--root', root, '--quiet'],
                          stdout=subprocess.PIPE, stderr=subprocess.STDOUT).returncode


def neg_toc_line(root, toc, line):
    p = os.path.join(root, toc)
    body = open(p, 'rb').read().decode('utf-8')
    open(p, 'wb').write((body.rstrip('\n') + '\n' + line + '\n').encode('utf-8'))


def negative(case):
    """返回 (通过?, 说明)。每个 case 在独立临时树里注入语音残留，断言校验必须失败。"""
    tmp = tempfile.mkdtemp(prefix='hgd-negvoice-')
    try:
        copy_tree(tmp)
        if case == 'toc-audio-line':
            neg_toc_line(tmp, 'HuaGuDuo.toc', 'Data\\VoiceIndex.lua')
            ok_toc = run_toc_check(tmp) != 0
            ok_new = not check(tmp)
            return (ok_toc and ok_new), 'check_toc=%s / voice_check=%s' % (
                '失败(期望)' if ok_toc else '通过(不符)', '失败(期望)' if ok_new else '通过(不符)')
        if case == 'toc-voice-module':
            neg_toc_line(tmp, 'HuaGuDuo_Wrath.toc', 'UI\\Voice.lua')
            ok_toc = run_toc_check(tmp) != 0
            ok_new = not check(tmp)
            return (ok_toc and ok_new), 'check_toc=%s / voice_check=%s' % (
                '失败(期望)' if ok_toc else '通过(不符)', '失败(期望)' if ok_new else '通过(不符)')
        if case == 'audio-file':
            d = os.path.join(tmp, 'Media', 'Voice', 'female_calm', 'mid')
            os.makedirs(d)
            open(os.path.join(d, 'deadbeef00.mp3'), 'wb').write(b'ID3\x03\x00')
            ok_toc = run_toc_check(tmp) != 0
            ok_new = not check(tmp)
            return (ok_toc and ok_new), 'check_toc=%s / voice_check=%s' % (
                '失败(期望)' if ok_toc else '通过(不符)', '失败(期望)' if ok_new else '通过(不符)')
        if case == 'voice-ref':
            p = os.path.join(tmp, 'UI', 'UI.lua')
            body = open(p, 'rb').read().decode('utf-8')
            open(p, 'wb').write((body.rstrip('\r\n') + '\r\nHuaGuDuo.Voice = {}\r\n').encode('utf-8'))
            ok_new = not check(tmp)
            return ok_new, 'voice_check=%s' % ('失败(期望)' if ok_new else '通过(不符)')
        if case == 'keyword-runtime':
            p = os.path.join(tmp, 'UI', 'UI.lua')
            body = open(p, 'rb').read().decode('utf-8')
            open(p, 'wb').write((body.rstrip('\r\n') + '\r\n-- 残留: 播放语音播报\r\n').encode('utf-8'))
            ok_new = not check(tmp)
            return ok_new, 'voice_check=%s' % ('失败(期望)' if ok_new else '通过(不符)')
        if case == 'keyword-undoc':
            open(os.path.join(tmp, 'NOTES-新文档.md'), 'w', encoding='utf-8').write('# 说明\n本文件提到音频。\n')
            ok_new = not check(tmp)
            return ok_new, 'voice_check=%s' % ('失败(期望)' if ok_new else '通过(不符)')
        if case == 'tts-key':
            p = os.path.join(tmp, 'UI', 'UI.lua')
            body = open(p, 'rb').read().decode('utf-8')
            body = body.replace('SETTINGS.keys = {\r\n',
                                'SETTINGS.keys = {\r\n\t{ key = "ttsEnabled", kind = "bool", def = false },\r\n', 1)
            open(p, 'wb').write(body.encode('utf-8'))
            ok_new = not check(tmp)
            return ok_new, 'voice_check=%s' % ('失败(期望)' if ok_new else '通过(不符)')
        raise SystemExit('未知负向用例: %s' % case)
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


CASES = ['toc-audio-line', 'toc-voice-module', 'audio-file', 'voice-ref', 'tts-key',
         'keyword-runtime', 'keyword-undoc']


def main(argv):
    global ROOT
    ap = argparse.ArgumentParser()
    ap.add_argument('--root', default=ROOT)
    ap.add_argument('--negative', default=None, choices=CASES + ['all'])
    a = ap.parse_args(argv[1:])
    ROOT = os.path.abspath(a.root)
    if a.negative:
        cases = CASES if a.negative == 'all' else [a.negative]
        fails = 0
        for c in cases:
            ok, why = negative(c)
            print('  %-16s %s  %s' % (c, '负向对照通过(校验确实失败)' if ok else '负向对照不成立', why))
            if not ok:
                fails += 1
        print('负向对照：%d/%d 成立' % (len(cases) - fails, len(cases)))
        return 0 if fails == 0 else 1
    ok = check(ROOT)
    if ok:
        print('语音下线校验：通过（无音频/无语音模块/无 TOC 登记/无注册表键/五页面板）')
        reg = getattr(check, 'registered', {})
        print('  关键字扫描：运行期 0 命中；例外登记 %d 个文件 / %d 处（全部不进包）'
              % (len(reg), sum(reg.values())))
        for rel in sorted(reg):
            print('    %-72s %4d  %s' % (rel, reg[rel], TOKEN_EXCEPTIONS.get(rel, '?')))
        return 0
    print('语音下线校验：失败 %d 项' % len(problems))
    for p in problems[:20]:
        print('  - ' + p)
    return 1


if __name__ == '__main__':
    sys.exit(main(sys.argv))
