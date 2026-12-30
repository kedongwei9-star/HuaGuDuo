#!/usr/bin/env python3
"""技能朗读音频生成（HUD 增强轮次）。

背景：WoW 插件不能调用系统 TTS，也不能在运行时合成语音，只能 PlaySoundFile 播放随包音频。
因此本脚本在**构建期**把 APL 里实际会出现的技能名离线合成成低码率 mp3，插件运行时按
「技能名 → 哈希文件名」查表播放（表在 Data/VoiceIndex.lua）。

输入：APL/<flavor>/APL_*.lua 四端全部专精数据（只读，不改 APL）。
       提取口径：
         1) ActionList 行 `{ id, "spell", "技能名" }` 的第三列（APL 自己声明的显示名）；
         2) 行内宏 / 所有字符串字面量里 `/cast`、`/use`、`#showtooltip` 后面的技能/物品名
            （去掉 [@unit]/[nochanneling] 等条件与 (等级 N)/(rank N) 后缀）；
         3) 治疗系 APL 的 `names = { ... }` / `SName = { ... }` 显示名表 —— 这些 APL 的动作行由
            HealerCore 在运行期按 ID 拼出来（`names` 是唯一的"最终显示名"来源），
            只扫 1)/2) 会漏掉全部治疗技能（2026-12-30 修复: 治疗技能名此前整体没进索引）；
         4) tools/voice_extra.txt 手工补充名单（每行一个名字，# 开头为注释）——
            只存在于客户端 DBC、仓库里没有任何字面量的技能（如泰坦端魔改技能"圣光之锤"）
            只能靠这张补充名单进入索引。
       同一技能名在四端之间去重（按名字，不区分 flavor）。

输出：
  Media/Voice/<voice>/<vol>/<hash>.mp3   3 音色 × 3 音量 × N 个技能名
  Data/VoiceIndex.lua                    名字 → 哈希 的查表（生成物，随包）
  Media/Voice/voice_manifest.txt         文件数/总字节/音色/音量/生成参数（审阅用，不入包）

音色与音量：
  - 音色 = espeak-ng 的 Mandarin 变体（cmn + 音高变体），三档：女声沉稳/女声明亮/男声沉稳。
  - 音量 = 客户端没有逐次播放音量 API（3.3.5 只有 PlaySoundFile(path, channel)，
    音量只能改全局 CVar），因此按低/中/高三档增益**预生成**成三份文件，运行时换目录即可。

依赖（构建机，不入包）：
  - espeak-ng 可执行文件 + espeak-ng-data（本项目用 piper 发行包内自带的 espeak-ng 1.52）
  - ffmpeg（libmp3lame）
  用法：
    python3 tools/gen_voice.py --espeak /path/to/espeak-ng --data /path/to/espeak（含 espeak-ng-data）
    python3 tools/gen_voice.py --out /tmp/voice-out --dry-run     # 只统计不生成

体积红线：音频总量 ≤ 8MB；超出时脚本以退出码 1 报错（需降码率/减音色/按端分包并说明）。
"""
import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import threading
from concurrent.futures import ThreadPoolExecutor

VOICES = [
    # key 目录名, 显示名, espeak 变体参数
    ("female_calm", "女声沉稳", ["-v", "cmn+f4", "-s", "150", "-p", "42"]),
    ("female_bright", "女声明亮", ["-v", "cmn+f3", "-s", "185", "-p", "62"]),
    ("male_calm", "男声沉稳", ["-v", "cmn+m3", "-s", "135", "-p", "28"]),
]
# 音色分组(元数据唯一来源: 写进 Data/VoiceIndex.lua, 运行期只认索引)
VOICE_GROUPS = {"female_calm": "female", "female_bright": "female", "male_calm": "male"}
# 风格原型: 只描述"这个合成音色的听感", 不对应任何真实人物/演员/NPC 声音
VOICE_STYLE = {"female_calm": "沉稳", "female_bright": "明亮", "male_calm": "醇厚"}
# [2026-12-30 设置面板 6 页] 主包音色位(只有元数据, 不生成音频):
# 音频由"可选音色包"提供; 未安装时设置页显式标"未安装"并禁用试听, 绝不静默回落到基础音色.
# 命名用风格原型(联盟·王者/部落·战歌/中立·时光), 不使用/克隆暴雪 NPC 或演员声音.
PLANNED_VOICES = [
    # key 目录名, 显示名, 分组, 风格
    ("alliance_king", "联盟·王者", "alliance", "庄严"),
    ("horde_war_song", "部落·战歌", "horde", "激昂"),
    ("neutral_time", "中立·时光", "neutral", "悠远"),
]
# 分组显示顺序与名称(运行期只认索引; 敌对组本包不提供音色, 仍列出以便可选包挂载)
VOICE_GROUP_ORDER = [
    ("female", "基础·女声"),
    ("male", "基础·男声"),
    ("alliance", "联盟"),
    ("horde", "部落"),
    ("neutral", "中立"),
    ("enemy", "敌对"),
]
VOLUMES = [
    # key 目录名, 显示名, ffmpeg 增益
    ("low", "低", "-9dB"),
    ("mid", "中", "-3dB"),
    ("high", "高", "0dB"),
]
MAX_AUDIO_BYTES = 8 * 1024 * 1024

ROW_RE = re.compile(r'\{\s*[^,{}]+?,\s*"(spell|macro|item)"\s*,\s*("(?:[^"\\]|\\.)*"|[^,}]+)')
STR_RE = re.compile(r'"((?:[^"\\]|\\.)*)"')
CAST_RE = re.compile(r'(?:/cast|/use|#showtooltip)\s*(?:\[[^\]]*\]\s*)*([^\\"/\n;]+)')
RANK_RE = re.compile(r'\((?:等级|rank)\s*\d+\)\s*$', re.I)
CJK_RE = re.compile(r'[\u3400-\u9fff]')
# 治疗系 APL 的显示名表: names = { big = "神圣之光", ... } / SName = { HealingWave = "治疗波" }
NAMES_TABLE_RE = re.compile(r'\b(?:names|SName|NAMES|SpellNames|SNAMES)\s*=\s*\{([^{}]*)\}', re.S)
NAMED_STR_RE = re.compile(r'[A-Za-z_][A-Za-z0-9_]*\s*=\s*"((?:[^"\\]|\\.)*)"')
EXTRA_FILE = "voice_extra.txt"


def clean_name(s):
    s = (s or "").strip()
    s = s.lstrip("!").strip()
    s = s.split(";")[0]
    s = re.sub(r"\[[^\]]*\]", " ", s)
    s = RANK_RE.sub("", s).strip()
    s = re.sub(r"\s+", " ", s)
    return s


def valid_name(s):
    if not s or len(s) > 24:
        return False
    if CJK_RE.search(s):
        return True
    # 英文技能名（部分端 APL 用英文名），排除纯数字/符号/命令词
    return bool(re.match(r"^[A-Za-z][A-Za-z' -]{2,}$", s))


def extract_names(root):
    spell, macro, named = set(), set(), set()
    for flavor in ("titan", "mop", "tbc", "vanilla"):
        d = os.path.join(root, "APL", flavor)
        if not os.path.isdir(d):
            continue
        for fn in sorted(os.listdir(d)):
            if not (fn.startswith("APL_") and fn.endswith(".lua")):
                continue
            text = open(os.path.join(d, fn), encoding="utf-8", errors="replace").read()
            for m in ROW_RE.finditer(text):
                kind, third = m.group(1), m.group(2).strip()
                if kind == "spell" and third.startswith('"'):
                    nm = clean_name(third[1:-1])
                    if valid_name(nm):
                        spell.add(nm)
            for m in STR_RE.finditer(text):
                s = m.group(1).replace("\\n", "\n")
                for c in CAST_RE.finditer(s):
                    nm = clean_name(c.group(1))
                    if valid_name(nm):
                        macro.add(nm)
            # 3) 治疗系显示名表: names/SName 里的值就是最终朗读名
            for block in NAMES_TABLE_RE.finditer(text):
                for m in NAMED_STR_RE.finditer(block.group(1)):
                    nm = clean_name(m.group(1))
                    if valid_name(nm):
                        named.add(nm)
    extra = read_extra(root)
    return sorted(spell | macro | named | set(extra)), spell | named, macro | set(extra)


def read_extra(root):
    """手工补充名单: 只存在于客户端 DBC 的技能名(仓库里没有字面量)从这里进索引。"""
    path = os.path.join(root, "tools", EXTRA_FILE)
    if not os.path.isfile(path):
        return set()
    out = set()
    for line in open(path, encoding="utf-8"):
        line = line.split("#", 1)[0].strip()
        if line and valid_name(line):
            out.add(line)
    return out


def name_hash(name):
    return hashlib.sha1(name.encode("utf-8")).hexdigest()[:10]


def run(cmd, env=None):
    p = subprocess.run(cmd, capture_output=True, env=env)
    if p.returncode != 0:
        raise RuntimeError("命令失败: %s\n%s" % (" ".join(cmd), p.stderr.decode("utf-8", "replace")[:800]))
    return p


def synth_one(espeak, data_dir, text, voice_args, wav_path):
    env = dict(os.environ)
    env["ESPEAK_DATA_PATH"] = data_dir
    env["LD_LIBRARY_PATH"] = data_dir + ":" + env.get("LD_LIBRARY_PATH", "")
    with tempfile.NamedTemporaryFile("w", suffix=".txt", delete=False, encoding="utf-8") as f:
        f.write(text + "\n")
        txt = f.name
    try:
        run([espeak] + voice_args + ["-w", wav_path, "-f", txt], env=env)
    finally:
        os.unlink(txt)


SILENCE_TRIM = ("silenceremove=start_periods=1:start_silence=0.02:start_threshold=-45dB:"
                "stop_periods=-1:stop_silence=0.02:stop_threshold=-45dB")


def encode(ffmpeg, wav, out_mp3, gain):
    # 8kbps/16kHz 单声道 + 去首尾静音: 语音仍可听清, 单文件约 1.6KB, 4320 个文件约 7MB(红线 8MB)
    run([ffmpeg, "-hide_banner", "-loglevel", "error", "-y", "-i", wav,
         "-af", "%s,volume=%s" % (SILENCE_TRIM, gain), "-ac", "1", "-ar", "16000",
         "-codec:a", "libmp3lame", "-b:a", "8k", out_mp3])


def write_index(repo, names, files_count):
    #[2026-12-30 设置面板 6 页] 音色条目增加 style/installed 两个字段:
    #  installed=true 表示音频随本包分发; false 表示只是"音色位", 音频在可选包里.
    #  分组顺序/显示名也写进索引(voiceGroups), 运行期不再手写第二份.
    def voice_line(k, lb, group, style, installed):
        return ('{ key = "%s", label = "%s", group = "%s", style = "%s", installed = %s, prefix = "%s" }'
                % (k, lb, group, style, "true" if installed else "false", k))
    voices = []
    for k, lb, _ in VOICES:
        voices.append(voice_line(k, lb, VOICE_GROUPS.get(k, "female"), VOICE_STYLE.get(k, "沉稳"), True))
    for k, lb, group, style in PLANNED_VOICES:
        voices.append(voice_line(k, lb, group, style, False))
    lines = [
        "--[生成物, 勿手改] 由 tools/gen_voice.py 从四端 APL 提取技能名并离线合成音频后生成.",
        "-- 运行时按 名字 → 哈希 查表, 再拼 Media\\Voice\\<voice>\\<vol>\\<hash>.mp3; 查不到=静默跳过.",
        "-- installed=false 的音色位只有元数据(音频在可选包): 设置页显式标未安装并禁用试听, 不静默回落.",
        "HuaGuDuo = HuaGuDuo or {}",
        "HuaGuDuo.VoiceIndex = {",
        "\tversion = 1,",
        "\tfiles = %d," % files_count,
        "\tvoices = { %s }," % ", ".join(voices),
        "\tvoiceGroups = { %s }," % ", ".join(
            '{ key = "%s", label = "%s" }' % (k, lb) for k, lb in VOICE_GROUP_ORDER),
        "\tvolumes = { %s }," % ", ".join(
            '{ key = "%s", label = "%s", prefix = "%s" }' % (k, lb, k) for k, lb, _g in VOLUMES),
        "\tnames = {",
    ]
    for nm in names:
        lines.append('\t\t["%s"] = "%s",' % (nm.replace("\\", "\\\\").replace('"', '\\"'), name_hash(nm)))
    lines.append("\t},")
    lines.append("}")
    path = os.path.join(repo, "Data", "VoiceIndex.lua")
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    return path


def collect_stats(out_root):
    total, count, per_voice = 0, 0, {}
    for vkey, _, _ in VOICES:
        for volkey, _, _ in VOLUMES:
            d = os.path.join(out_root, vkey, volkey)
            if not os.path.isdir(d):
                continue
            for fn in os.listdir(d):
                if fn.endswith(".mp3"):
                    sz = os.path.getsize(os.path.join(d, fn))
                    total += sz
                    count += 1
                    per_voice[vkey] = per_voice.get(vkey, 0) + sz
    return total, count, per_voice


def write_manifest(root, names, total, count, per_voice):
    # 清单写到 docs/qa（不进包；Media 下只允许音频文件, .txt 会被 package.py 判违规）
    qa_dir = os.path.join(root, "docs", "qa")
    os.makedirs(qa_dir, exist_ok=True)
    manifest = os.path.join(qa_dir, "voice_manifest.txt")
    with open(manifest, "w", encoding="utf-8", newline="\n") as f:
        f.write("技能名数: %d\n音频文件数: %d\n音频总字节: %d (%.2f MB)\n"
                % (len(names), count, total, total / 1048576.0))
        for vkey, vlabel, _ in VOICES:
            f.write("音色 %s(%s): %.2f MB\n" % (vkey, vlabel, per_voice.get(vkey, 0) / 1048576.0))
        f.write("音量档: %s\n编码: mp3 mono 16000Hz 8kbps(去首尾静音)\n"
                % ", ".join("%s(%s,%s)" % (k, lb, g) for k, lb, g in VOLUMES))
    print("清单: %s" % os.path.relpath(manifest, root))


def main(argv):
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", default=os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    ap.add_argument("--espeak", default=os.environ.get("ESPEAK_BIN", "espeak-ng"))
    ap.add_argument("--data", default=os.environ.get("ESPEAK_DATA", ""))
    ap.add_argument("--ffmpeg", default="ffmpeg")
    ap.add_argument("--out", default=None, help="音频输出根目录(默认 <root>/Media/Voice)")
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--limit", type=int, default=0, help="只生成前 N 个名字(调试)")
    ap.add_argument("--jobs", type=int, default=6, help="并行度(默认 6)")
    ap.add_argument("--resume", action="store_true", help="保留已有音频, 只补缺失文件")
    ap.add_argument("--index-only", action="store_true", help="不合成, 只按现有音频重写索引与清单")
    a = ap.parse_args(argv[1:])

    root = os.path.abspath(a.root)
    names, spell, macro = extract_names(root)
    if a.limit:
        names = names[:a.limit]
    print("提取技能名: 技能/显示名 %d + 宏内施法 %d → 去重并集 %d (手工补充 %d)"
          % (len(spell), len(macro), len(names), len(read_extra(root))))
    if a.dry_run:
        print(json.dumps(names[:40], ensure_ascii=False))
        return 0

    out_root = os.path.abspath(a.out or os.path.join(root, "Media", "Voice"))
    if a.index_only:
        total, count, per_voice = collect_stats(out_root)
        idx = write_index(root, names, count)
        write_manifest(root, names, total, count, per_voice)
        print("索引: %s | 音频 %d 个 / %.2f MB" % (os.path.relpath(idx, root), count, total / 1048576.0))
        return 0 if total <= MAX_AUDIO_BYTES else 1
    if not os.path.isfile(a.espeak):
        print("找不到 espeak-ng: %s" % a.espeak)
        return 2
    data_dir = a.data or os.path.dirname(os.path.abspath(a.espeak))
    if not os.path.isdir(os.path.join(data_dir, "espeak-ng-data")):
        print("找不到 espeak-ng-data（--data 应指向包含 espeak-ng-data 的目录）: %s" % data_dir)
        return 2

    if os.path.isdir(out_root) and not a.resume:
        shutil.rmtree(out_root)
    tmp = tempfile.mkdtemp(prefix="hgd-voice-")
    tasks = [(nm, vkey, vargs) for nm in names for vkey, _, vargs in VOICES]
    lock = threading.Lock()
    done = [0]

    def work(task):
        nm, vkey, vargs = task
        h = name_hash(nm)
        wav = os.path.join(tmp, "%s-%s.wav" % (h, vkey))
        synth_one(a.espeak, data_dir, nm, vargs, wav)
        try:
            for volkey, _, gain in VOLUMES:
                d = os.path.join(out_root, vkey, volkey)
                os.makedirs(d, exist_ok=True)
                mp3 = os.path.join(d, h + ".mp3")
                # --resume: 已存在且非空的文件跳过合成, 只补缺
                if a.resume and os.path.isfile(mp3) and os.path.getsize(mp3) > 0:
                    continue
                encode(a.ffmpeg, wav, mp3, gain)
        finally:
            os.unlink(wav)
        with lock:
            done[0] += 1
            if done[0] % 20 == 0:
                print("  已处理 %d/%d 个技能×音色" % (done[0], len(tasks)), flush=True)

    try:
        # 生成是"起子进程 + 等 I/O"型任务, 并行能成倍缩短墙钟; 默认 6 路
        with ThreadPoolExecutor(max_workers=max(1, a.jobs)) as pool:
            list(pool.map(work, tasks))
    finally:
        shutil.rmtree(tmp, ignore_errors=True)

    total, count, per_voice = collect_stats(out_root)

    if a.out is None:
        idx = write_index(root, names, count)
        print("索引: %s" % os.path.relpath(idx, root))
    write_manifest(root, names, total, count, per_voice)
    if total > MAX_AUDIO_BYTES:
        print("超体积红线 8MB, 需降码率/减音色/按端分包")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
