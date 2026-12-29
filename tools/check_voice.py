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
VOICES = ['female_calm', 'female_bright', 'male_calm']
VOLUMES = ['low', 'mid', 'high']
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
    problems = []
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
    print('索引技能名 %d 个 | 可推荐技能名 %d 个 | 期望文件 %d | 实际存在 %d | 音频 %.2f MB（红线 8MB）'
          % (len(pairs), len(expect), len(pairs) * len(VOICES) * len(VOLUMES), count, total / 1048576.0))
    for v in VOICES:
        sz = 0
        for vol in VOLUMES:
            d = os.path.join(VOICE_DIR, v, vol)
            if os.path.isdir(d):
                sz += sum(os.path.getsize(os.path.join(d, f)) for f in os.listdir(d) if f.endswith('.mp3'))
        print('  音色 %-14s %5.2f MB' % (v, sz / 1048576.0))
    if problems:
        for p in problems[:20]:
            print('  FAIL ' + p)
        return 1
    print('  每个名字 9 个文件齐全、与可推荐技能名一一对应、体积达标')
    return 0


if __name__ == '__main__':
    sys.exit(main())
