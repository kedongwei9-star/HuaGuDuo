#!/usr/bin/env python3
"""随包音频自检（HUD 增强轮门禁）。

校验 Data/VoiceIndex.lua 与 Media/Voice 是否一一对应，并与"可推荐技能名"对拍：
  1) 每个索引技能名 × 3 音色 × 3 音量 都有非空 mp3（缺一个就报）；
  2) 磁盘上没有索引之外的多余 mp3（防止改名后残留）；
  3) 音频总量 ≤8MB（用户红线）；
  4) **完整性对拍**（2026-12-30 新增）：由 tools/gen_voice.py 的同一套提取器复算
     "APL 行内技能名 + 宏内施法名 + 治疗显示名表 + tools/voice_extra.txt"，
     要求每个可推荐技能名都在索引里 —— 缺一个就是"该技能朗读不出来"（noindex）；
  5) 索引声明的文件数 files 必须等于实际存在的 mp3 数。
退出码: 0 通过, 1 有缺失/多余/超体积/对拍不一致。
"""
import importlib.util
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
INDEX = os.path.join(ROOT, 'Data', 'VoiceIndex.lua')
VOICE_DIR = os.path.join(ROOT, 'Media', 'Voice')
# [2026-12-30 总览修复] 音色/音量的 key 只在 tools/gen_voice.py 定义一次(生成器),
# 运行期只在 Data/VoiceIndex.lua(生成物) 里; 本脚本从这两处读, 不再手抄第三份
# [2026-12-30 设置面板 6 页] 音色条目多了 style/installed:
#   installed=true  = 音频随本包分发(必须 3 音色 × 3 音量齐全)
#   installed=false = 只有元数据的"音色位"(音频在可选包, 本包必须没有对应目录)
VOICE_META = re.compile(
    r'\{ key = "([^"]+)", label = "([^"]*)", group = "([^"]*)", style = "([^"]*)", '
    r'installed = (true|false), prefix = "([^"]+)" \}')
VOICE_GROUP_META = re.compile(r'\{ key = "([^"]+)", label = "([^"]*)" \}')
VOLUME_META = re.compile(r'\{ key = "([^"]+)", label = "([^"]*)", prefix = "([^"]+)" \}')
VOICES = []
PLANNED = []
VOLUMES = []
MAX_BYTES = 8 * 1024 * 1024

PAIR = re.compile(r'\["((?:[^"\\]|\\.)*)"\]\s*=\s*"([0-9a-f]{10})"')
FILES_DECL = re.compile(r'files\s*=\s*(\d+)')


def load_extractor():
    path = os.path.join(ROOT, 'tools', 'gen_voice.py')
    spec = importlib.util.spec_from_file_location('hgd_gen_voice', path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def main():
    if not os.path.isfile(INDEX):
        print('缺少索引: %s' % INDEX)
        return 1
    text = open(INDEX, encoding='utf-8').read()
    pairs = PAIR.findall(text)
    if not pairs:
        print('索引里没有任何 名字→哈希 条目')
        return 1
    # [2026-12-30 总览修复] 预设(音色×音量)元数据只认索引里那一份, 并和生成器定义对拍:
    #   索引 voices/volumes 的 key/名称/分组/文件前缀 → 决定 Media/Voice 下的实际目录;
    #   缺元数据/与生成器不一致 = 显式失败(不再靠"默认 female_calm"兜底)
    vm = VOICE_META.findall(text)
    lm = VOLUME_META.findall(text)
    gm = VOICE_GROUP_META.findall(text)
    if not vm or not lm:
        print('索引缺少 voices/volumes 元数据(key/label/group/prefix)')
        return 1
    problems = []
    gv0 = load_extractor()
    gen_voices = [(k, lb) for k, lb, _args in gv0.VOICES]
    gen_planned = [(k, lb, g, st) for k, lb, g, st in gv0.PLANNED_VOICES]
    gen_vols = [(k, lb) for k, lb, _gain in gv0.VOLUMES]
    inst_meta = [(k, lb, g, st, p) for k, lb, g, st, ins, p in vm if ins == 'true']
    plan_meta = [(k, lb, g, st, p) for k, lb, g, st, ins, p in vm if ins == 'false']
    if [(k, lb) for k, lb, _g, _st, _p in inst_meta] != gen_voices:
        problems.append('索引已安装音色与 tools/gen_voice.py 不一致: 索引 %s / 生成器 %s'
                        % ([k for k, *_ in inst_meta], [k for k, _ in gen_voices]))
    if [(k, lb, g, st) for k, lb, g, st, _p in plan_meta] != gen_planned:
        problems.append('索引未安装音色位与生成器 PLANNED_VOICES 不一致: 索引 %s / 生成器 %s'
                        % ([k for k, *_ in plan_meta], [k for k, *_ in gen_planned]))
    if [(k, lb) for k, lb in gm] != list(gv0.VOICE_GROUP_ORDER):
        problems.append('索引音色分组顺序/名称与生成器 VOICE_GROUP_ORDER 不一致')
    if [(k, lb) for k, lb, _p in lm] != gen_vols:
        problems.append('索引音量档与 tools/gen_voice.py 不一致: 索引 %s / 生成器 %s'
                        % ([k for k, *_ in lm], [k for k, _ in gen_vols]))
    group_keys = set(k for k, _ in gv0.VOICE_GROUP_ORDER)
    for k, _lb, g, st, p in inst_meta + plan_meta:
        if not g:
            problems.append('音色 %s 缺少分组(group)' % k)
        elif g not in group_keys:
            problems.append('音色 %s 的分组(%s)不在 voiceGroups 里' % (k, g))
        if not st:
            problems.append('音色 %s 缺少风格(style)' % k)
        if p != k:
            problems.append('音色 %s 的文件前缀(%s)与约定(目录名=key)不一致' % (k, p))
    for k, _lb, p in lm:
        if p != k:
            problems.append('音量档 %s 的文件前缀(%s)与约定(目录名=key)不一致' % (k, p))
    VOICES[:] = [p for _k, _lb, _g, _st, p in inst_meta]
    PLANNED[:] = [p for _k, _lb, _g, _st, p in plan_meta]
    VOLUMES[:] = [p for _k, _lb, p in lm]
    total, count = 0, 0

    on_disk = set()
    names = set()
    for name, h in pairs:
        names.add(name)
        for v in VOICES:
            for vol in VOLUMES:
                p = os.path.join(VOICE_DIR, v, vol, h + '.mp3')
                rel = os.path.normpath(os.path.relpath(p, ROOT))
                on_disk.add(rel)
                if not os.path.isfile(p):
                    problems.append('缺音频: %s' % rel)
                elif os.path.getsize(p) <= 0:
                    problems.append('空音频: %s' % rel)
                else:
                    total += os.path.getsize(p)
                    count += 1
    extra = []
    for r, _, fs in os.walk(VOICE_DIR):
        for f in fs:
            if not f.endswith('.mp3'):
                problems.append('Media/Voice 下出现非 mp3: %s' % os.path.relpath(os.path.join(r, f), ROOT))
                continue
            rel = os.path.normpath(os.path.relpath(os.path.join(r, f), ROOT))
            if rel not in on_disk:
                extra.append(rel)
    if extra:
        problems.append('索引之外的多余音频 %d 个(应清理): %s' % (len(extra), extra[:3]))

    # 4) 完整性对拍: 可推荐技能名必须全部有音频
    gv = load_extractor()
    expect, _spell, _macro = gv.extract_names(ROOT)
    missing = [n for n in expect if n not in names]
    if missing:
        problems.append('可推荐技能名缺索引 %d 个(noindex): %s' % (len(missing), missing[:8]))
    stale = [n for n in names if n not in set(expect)]
    if stale:
        problems.append('索引里有已不再推荐的名字 %d 个(可清理): %s' % (len(stale), stale[:8]))

    # 5) 索引声明的文件数
    m = FILES_DECL.search(text)
    decl = int(m.group(1)) if m else -1
    if decl != count:
        problems.append('索引 files=%d 与实际 mp3 %d 不一致' % (decl, count))

    if total > MAX_BYTES:
        problems.append('音频总量 %.2fMB 超红线 8MB' % (total / 1048576.0))
    # 6) 全预设解析: 每个 音色×音量 目录都必须真实存在且条数与索引一致(缺目录=该预设整体不可用)
    need = len(pairs)
    for v in VOICES:
        for vol in VOLUMES:
            d = os.path.join(VOICE_DIR, v, vol)
            if not os.path.isdir(d):
                problems.append('预设目录缺失: Media/Voice/%s/%s' % (v, vol))
                continue
            got = len([f for f in os.listdir(d) if f.endswith('.mp3')])
            if got != need:
                problems.append('预设 %s/%s 音频 %d 个, 应为 %d 个' % (v, vol, got, need))
    # 7) 未安装音色位: 本包不得出现对应目录(音频属于可选包, 出现即"伪装已安装")
    for v in PLANNED:
        d = os.path.join(VOICE_DIR, v)
        if os.path.isdir(d):
            problems.append('未安装音色位 %s 却有音频目录(应由可选包提供, 主包不得伪装)' % v)
    print('索引技能名 %d 个 | 可推荐技能名 %d 个 | 已安装音色 %d | 未安装音色位 %d | 期望文件 %d | 实际存在 %d | 音频 %.2f MB（红线 8MB）'
          % (len(pairs), len(expect), len(VOICES), len(PLANNED),
             len(pairs) * len(VOICES) * len(VOLUMES), count, total / 1048576.0))
    for v in VOICES:
        sz = 0
        for vol in VOLUMES:
            d = os.path.join(VOICE_DIR, v, vol)
            if os.path.isdir(d):
                sz += sum(os.path.getsize(os.path.join(d, f)) for f in os.listdir(d) if f.endswith('.mp3'))
        print('  音色 %-14s %5.2f MB' % (v, sz / 1048576.0))
    if PLANNED:
        print('  未安装音色位: %s（元数据/下拉可见, 试听禁用, 音频由可选包提供）' % ', '.join(PLANNED))
    if problems:
        for p in problems[:20]:
            print('  FAIL ' + p)
        return 1
    print('  每个名字 9 个文件齐全、与可推荐技能名一一对应、体积达标')
    return 0


if __name__ == '__main__':
    sys.exit(main())
