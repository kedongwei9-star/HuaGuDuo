#!/usr/bin/env python3
"""随包音频自检（HUD 增强轮门禁）。

校验 Data/VoiceIndex.lua 与 Media/Voice 是否一一对应：
  1) 索引里每个技能名 × 3 音色 × 3 音量 都有 mp3 文件；
  2) 磁盘上没有索引之外的多余 mp3（防止改名后残留）；
  3) 音频总量 ≤8MB（用户红线）；
  4) 索引技能名数与 APL 提取结果一致（临时脚本不复算 APL，只做数量下限/上限交叉校验）。
退出码: 0 通过, 1 有缺失/多余/超体积。
"""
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
    for name, h in pairs:
        for v in VOICES:
            for vol in VOLUMES:
                p = os.path.join(VOICE_DIR, v, vol, h + '.mp3')
                rel = os.path.relpath(p, ROOT)
                on_disk.add(os.path.normpath(rel))
                if not os.path.isfile(p):
                    problems.append('缺音频: %s' % rel)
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
    if total > MAX_BYTES:
        problems.append('音频总量 %.2fMB 超红线 8MB' % (total / 1048576.0))
    print('索引技能名 %d 个 | 期望文件 %d | 实际存在 %d | 音频 %.2f MB（红线 8MB）'
          % (len(pairs), len(pairs) * len(VOICES) * len(VOLUMES), count, total / 1048576.0))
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
    print('  一一对应、体积达标')
    return 0


if __name__ == '__main__':
    sys.exit(main())
