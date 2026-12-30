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
  6) 六页->五页：UI/Settings6.lua 必须声明 5 页且没有语音页/语音下拉/试听入口。

负向对照（--negative <case>，故意把语音加回来，断言校验必须失败）：
  toc-audio-line   往兜底 TOC 加回一行 Data\\VoiceIndex.lua
  toc-voice-module 往 Wrath TOC 加回一行 UI\\Voice.lua
  audio-file       往 Media/ 放一个 .mp3
  voice-ref        往 UI/UI.lua 写回 HuaGuDuo.Voice 引用
  tts-key          往设置键注册表加回 ttsEnabled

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


CASES = ['toc-audio-line', 'toc-voice-module', 'audio-file', 'voice-ref', 'tts-key']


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
        return 0
    print('语音下线校验：失败 %d 项' % len(problems))
    for p in problems[:20]:
        print('  - ' + p)
    return 1


if __name__ == '__main__':
    sys.exit(main(sys.argv))
