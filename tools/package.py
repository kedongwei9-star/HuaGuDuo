#!/usr/bin/env python3
"""白名单打包（M5）：单一安装包 + 文件清单 + 哈希。

白名单（方案 §5/§9，包里只有运行必需的东西）：
  HuaGuDuo.toc + HuaGuDuo_Vanilla/_TBC/_Wrath/_Mists.toc
  Core/ APL/ UI/ Data/ Media/ Libs/            （递归全量）
黑白名单（发布整改 readiness）：
  白名单：上述 5 个 TOC + Core/ APL/ UI/ Data/ Media/ Libs/ + 根级合规物 LICENSE / THIRD_PARTY_NOTICES.md
          （[2026-12-30 readiness] 合规物此前只留在仓库与发布页，M5-R4 登记为遗留项；发行包应自带）
  黑名单（一律不进包，出现即判失败）：
          docs/ tools/ contracts/ .git/ .github/ dist/ verification/ 以及任意 *.md / *.ps1 / *.json
          （ROOT_COMPLIANCE 是唯一例外：按文件名精确放行，不做后缀通配）

产物（默认落 <root>/dist/，该目录已被 .gitignore 忽略）：
  HuaGuDuo-<ver>.zip                安装包（顶层目录 HuaGuDuo/，固定时间戳，可复算）
  HuaGuDuo-<ver>-SHA256SUMS.txt     逐文件 SHA256（sha256sum -c 可直接校验解压目录）
  HuaGuDuo-<ver>-MD5SUMS.txt        逐文件 MD5
  HuaGuDuo-<ver>-MANIFEST.txt       逐文件 size/md5/sha256 + 结构断言摘要
  HuaGuDuo-<ver>.zip.sha256         安装包自身的 SHA256

用法：
  python3 tools/package.py                       # 打当前工作树
  python3 tools/package.py --version 5.0.0 --out dist
  python3 tools/package.py --root /tmp/pre-m5 --version 4.9.0 --label rollback
  python3 tools/package.py --out dist-qa --label candidate    # 候选包: 同时产出
                                                              # HuaGuDuo-5.0.0-candidate.zip 与
                                                              # HuaGuDuo-5.0.0-candidate-SHA256SUMS.txt
  python3 tools/package.py --verify dist-qa/HuaGuDuo-5.0.0-candidate.zip   # 候选包可直接复算
  python3 tools/package.py --verify dist/HuaGuDuo-5.0.0.zip   # 复算哈希 + 结构校验
退出码：0 通过；1 打包/校验失败；2 结构问题。
"""
import argparse
import hashlib
import os
import re
import shutil
import sys
import tempfile
import zipfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_toc  # noqa: E402  （同目录的 TOC 校验器，打包前必须过）

ADDON_DIR = 'HuaGuDuo'
# [2026-12-31 语音/朗读下线] 主包不再分发任何音频音频/语音模块: 出现即判失败(负向对照落点).
# 原红线(音频 ≤8MB / 整包 ≤12MB)保留整包上限, 音频红线随功能一起删除.
AUDIO_RE = re.compile(r'\.(mp3|ogg|wav)$', re.I)
VOICE_FILE_RE = re.compile(r'(VoiceIndex\.lua$|UI/Voice\.lua$|Media/Voice/)', re.I)
MAX_ZIP_BYTES = 12 * 1024 * 1024
TOCS = ['HuaGuDuo.toc', 'HuaGuDuo_Vanilla.toc', 'HuaGuDuo_TBC.toc',
        'HuaGuDuo_Wrath.toc', 'HuaGuDuo_Mists.toc']
RUNTIME_DIRS = ['Core', 'APL', 'UI', 'Data', 'Media', 'Libs']
# [2026-12-30 readiness] 根级合规物：发行包自带的许可证与第三方声明。
# 按文件名精确放行（不吃 FORBIDDEN_SUFFIX 的 *.md 通配），LICENSE 缺失即判失败。
ROOT_COMPLIANCE = ('LICENSE', 'THIRD_PARTY_NOTICES.md')
FORBIDDEN_DIRS = ('docs', 'tools', 'contracts', '.git', '.github', 'dist', 'verification')
FORBIDDEN_SUFFIX = ('.md', '.ps1', '.json', '.zip', '.txt', '.yml', '.yaml')
FIXED_DATE = (1980, 1, 1, 0, 0, 0)


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        for chunk in iter(lambda: f.read(1 << 20), b''):
            h.update(chunk)
    return h.hexdigest()


def md5_bytes(data):
    return hashlib.md5(data).hexdigest()


def sha256_bytes(data):
    return hashlib.sha256(data).hexdigest()


def read_version(root):
    meta, _ = check_toc.parse_toc(os.path.join(root, 'HuaGuDuo.toc'))
    return meta.get('Version', '')


def collect(root):
    """按白名单收集 (相对路径, 绝对路径)，路径统一用正斜杠（zip 内标准）。"""
    files, problems = [], []
    for t in TOCS:
        p = os.path.join(root, t)
        if os.path.isfile(p):
            files.append(t)
        elif t == TOCS[0]:
            problems.append('缺兜底 TOC: %s' % t)
        # 其余 flavor TOC 缺失时由 check_toc.py 判失败（--no-toc-check 的历史树只装存在的那个）
    for d in RUNTIME_DIRS:
        base = os.path.join(root, d)
        if not os.path.isdir(base):
            problems.append('缺运行目录: %s/' % d)
            continue
        for dirpath, dirnames, filenames in os.walk(base):
            dirnames[:] = sorted(dirnames)
            for name in sorted(filenames):
                full = os.path.join(dirpath, name)
                rel = os.path.relpath(full, root).replace(os.sep, '/')
                files.append(rel)
    # [2026-12-30 readiness] 根级合规物：精确文件名放行（LICENSE 必带，第三方声明有则带）
    for name in ROOT_COMPLIANCE:
        p = os.path.join(root, name)
        if os.path.isfile(p):
            files.append(name)
        elif name == ROOT_COMPLIANCE[0]:
            problems.append('缺合规物: %s（发行包必须自带许可证）' % name)
    # 黑名单兜底（即使有人误把 docs 放进 Core/ 也会被抓）
    for rel in files:
        top = rel.split('/')[0]
        if top in FORBIDDEN_DIRS:
            problems.append('黑名单目录混入: %s' % rel)
        if rel in ROOT_COMPLIANCE:
            continue  # 合规物按全名放行，不参与后缀黑名单
        if rel.lower().endswith(FORBIDDEN_SUFFIX):
            problems.append('非运行文件混入: %s' % rel)
    return sorted(set(files)), problems


# [2026-12-31 P3] 包内文本零关键字：英文标识符 + 中文自然语言残留(语音/播报/口播/音频)
TOKEN_RE = re.compile(r'(voice|tts|mp3|朗读|试听|音色|语音|播报|口播|音频)', re.I)
TOKEN_EXT = ('.lua', '.toc', '.md', '.txt')


def token_hits(base, files):
    """返回 [(rel, 命中数)]；只扫文本类运行文件/合规物（贴图是二进制，按字节扫描会误报）。"""
    out = []
    for rel in files:
        if not rel.lower().endswith(TOKEN_EXT):
            continue
        path = os.path.join(base, rel)
        try:
            text = open(path, encoding='utf-8', errors='replace').read()
        except OSError:
            continue
        n = len(TOKEN_RE.findall(text))
        if n:
            out.append((rel, n))
    return out


def audio_stats(root, files):
    """[2026-12-31 语音/朗读下线] 原先统计随包音频；现在改为"必须零音频"的反向断言。"""
    problems = []
    audio = [r for r in files if AUDIO_RE.search(r)]
    if audio:
        problems.append('主包不得再含随包音频（语音功能已移除）: %s' % audio[:5])
    voice = [r for r in files if VOICE_FILE_RE.search(r)]
    if voice:
        problems.append('主包不得含语音索引/播放器: %s' % voice[:5])
    hits = token_hits(root, files)
    if hits:
        problems.append('包内文本仍有已下线功能关键字: %s' % hits[:5])
    return audio, 0, problems


def build(root, out_dir, version, label, toc_check=True):
    if toc_check:
        rc = check_toc.check(root, quiet=True)
        if rc != 0:
            print('TOC 校验未通过，拒绝打包（先跑 python3 tools/check_toc.py 看明细）')
            return 1
    else:
        print('  已跳过 5-TOC 严格校验（--no-toc-check：只用于从历史 tag 打回滚包）')

    files, problems = collect(root)
    if problems:
        print('白名单收集失败：')
        for p in problems:
            print('  - ' + p)
        return 1

    audio, audio_bytes, audio_problems = audio_stats(root, files)
    if audio_problems:
        print('音频/语音残留校验失败：')
        for p in audio_problems:
            print('  - ' + p)
        return 1

    os.makedirs(out_dir, exist_ok=True)
    name = '%s-%s%s' % (ADDON_DIR, version, ('-' + label) if label else '')
    zip_path = os.path.join(out_dir, name + '.zip')

    if os.path.exists(zip_path):
        os.remove(zip_path)
    with zipfile.ZipFile(zip_path, 'w', zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        for rel in files:
            data = open(os.path.join(root, rel), 'rb').read()
            info = zipfile.ZipInfo('%s/%s' % (ADDON_DIR, rel), date_time=FIXED_DATE)
            info.compress_type = zipfile.ZIP_DEFLATED
            info.external_attr = 0o644 << 16
            info.create_system = 3
            z.writestr(info, data)

    # 清单：解压后可直接 `sha256sum -c`（路径相对安装目录）
    sha_lines, md5_lines, manifest = [], [], []
    total = 0
    for rel in files:
        data = open(os.path.join(root, rel), 'rb').read()
        total += len(data)
        sha, md5 = sha256_bytes(data), md5_bytes(data)
        sha_lines.append('%s  %s' % (sha, rel))
        md5_lines.append('%s  %s' % (md5, rel))
        manifest.append('%12d  %s  %s  %s' % (len(data), md5, sha, rel))

    def write(fn, text):
        with open(os.path.join(out_dir, fn), 'w', encoding='utf-8', newline='\n') as f:
            f.write(text)

    write(name + '-SHA256SUMS.txt', '\n'.join(sha_lines) + '\n')
    write(name + '-MD5SUMS.txt', '\n'.join(md5_lines) + '\n')
    write(name + '-MANIFEST.txt',
          '# HuaGuDuo %s 安装包文件清单（白名单：5 个 TOC + %s + 合规物 %s）\n'
          '# 结构：zip 顶层目录 %s/ → 解压到 Interface/AddOns/ 即安装完成\n'
          '# 文件数 %d，原始字节 %d，zip 字节 %d，zip SHA256 %s\n'
          '# 列：size  md5  sha256  path\n%s\n'
          % (version, '/'.join(d + '/' for d in RUNTIME_DIRS), '/'.join(ROOT_COMPLIANCE),
             ADDON_DIR, len(files), total, os.path.getsize(zip_path), sha256_file(zip_path),
             '\n'.join(manifest)))
    write(name + '.zip.sha256', '%s  %s\n' % (sha256_file(zip_path), os.path.basename(zip_path)))

    print('打包完成：%s' % zip_path)
    print('  版本 %s | 文件 %d | 原始 %d 字节 | zip %d 字节 | sha256 %s'
          % (version, len(files), total, os.path.getsize(zip_path), sha256_file(zip_path)))
    print('  音频/语音模块 0 个 / 文本关键字 0 处（语音功能已移除；整包红线 12MB，实际 %.2f MB）'
          % (os.path.getsize(zip_path) / 1048576.0,))
    print('  合规物 %s' % '/'.join([c for c in ROOT_COMPLIANCE if c in files]))
    print('  清单：%s-{SHA256SUMS,MD5SUMS,MANIFEST}.txt' % name)
    return verify(zip_path, out_dir)


def verify(zip_path, out_dir):
    """解压复算：结构断言 + 逐文件哈希与清单对拍（门禁「包内哈希清单可复算」）。"""
    stem = os.path.basename(zip_path)[:-4]
    sums = os.path.join(out_dir, stem + '-SHA256SUMS.txt')
    if not os.path.isfile(sums):
        print('缺哈希清单: %s' % sums)
        return 1
    want = {}
    for line in open(sums, encoding='utf-8'):
        line = line.rstrip('\n')
        if not line:
            continue
        h, rel = line.split('  ', 1)
        want[rel] = h
    tmp = tempfile.mkdtemp(prefix='hgd-pkg-')
    problems = []
    try:
        with zipfile.ZipFile(zip_path) as z:
            bad = z.testzip()
            if bad:
                problems.append('zip 内文件损坏: %s' % bad)
            z.extractall(tmp)
        top = os.path.join(tmp, ADDON_DIR)
        if not os.path.isdir(top):
            problems.append('解压后顶层目录不是 %s/' % ADDON_DIR)
        if sorted(os.listdir(tmp)) != [ADDON_DIR]:
            problems.append('解压后顶层出现多余条目: %s' % sorted(os.listdir(tmp)))
        toc_present = 0
        for t in TOCS:
            p = os.path.join(top, t)
            if os.path.isfile(p):
                toc_present += 1
            elif t in want:
                problems.append('包内缺 TOC: %s' % t)
        if toc_present == 0:
            problems.append('包内没有任何 TOC')
        elif toc_present < len([t for t in TOCS if t in want]):
            problems.append('包内 TOC 数与清单不符')
        for d in RUNTIME_DIRS:
            if not os.path.isdir(os.path.join(top, d)):
                problems.append('包内缺目录: %s/' % d)
        got = {}
        for dirpath, dirnames, filenames in os.walk(top):
            dirnames[:] = sorted(dirnames)
            for f in sorted(filenames):
                rel = os.path.relpath(os.path.join(dirpath, f), top).replace(os.sep, '/')
                got[rel] = sha256_file(os.path.join(dirpath, f))
        if set(got) != set(want):
            problems.append('包内文件与清单不一致：多 %s / 少 %s'
                            % (sorted(set(got) - set(want))[:5], sorted(set(want) - set(got))[:5]))
        diff = [r for r in sorted(set(got) & set(want)) if got[r] != want[r]]
        if diff:
            problems.append('哈希不符: %s' % diff[:5])
        for rel in got:
            if rel in ROOT_COMPLIANCE:
                continue  # [2026-12-30 readiness] 合规物按全名放行
            top_dir = rel.split('/')[0]
            if top_dir in FORBIDDEN_DIRS or rel.lower().endswith(FORBIDDEN_SUFFIX):
                problems.append('包内出现非运行文件: %s' % rel)
        if ROOT_COMPLIANCE[0] not in got:
            problems.append('包内缺合规物: %s' % ROOT_COMPLIANCE[0])
        if any(rel.startswith('.git/') for rel in got):
            problems.append('包内出现 .git')
        # [2026-12-31 语音/朗读下线] 包内必须零音频、零语音索引/播放器（解压后逐文件复算）
        audio = {r: h for r, h in got.items() if AUDIO_RE.search(r)}
        if audio:
            problems.append('包内出现随包音频（语音功能已移除）: %s' % sorted(audio)[:5])
        voice = [r for r in got if VOICE_FILE_RE.search(r)]
        if voice:
            problems.append('包内出现语音索引/播放器: %s' % voice[:5])
        # [2026-12-31 P3] 包内文本关键字复算（解压后逐文件）：必须 0
        tok = token_hits(top, list(got))
        if tok:
            problems.append('包内文本仍有已下线功能关键字: %s' % tok[:5])
        if os.path.getsize(zip_path) > MAX_ZIP_BYTES:
            problems.append('整包 %.2fMB 超红线 12MB' % (os.path.getsize(zip_path) / 1048576.0))
    finally:
        shutil.rmtree(tmp, ignore_errors=True)

    if problems:
        print('  结构/哈希校验失败 %d 项：' % len(problems))
        for p in problems:
            print('    - ' + p)
        return 1
    n_toc = len([r for r in want if '/' not in r and r.endswith('.toc')])
    print('  结构校验：顶层 %s/、%d 个 TOC、%d 个文件、无 docs/tools/contracts/.git、哈希逐条复算一致'
          % (ADDON_DIR, n_toc, len(want)))
    print('  音频/语音模块：0 个（语音功能已移除）')
    return 0


def main(argv):
    ap = argparse.ArgumentParser()
    ap.add_argument('--root', default=os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    ap.add_argument('--out', default=None)
    ap.add_argument('--version', default=None)
    ap.add_argument('--label', default='')
    ap.add_argument('--verify', default=None, help='只校验已有 zip（与同目录哈希清单对拍）')
    ap.add_argument('--no-toc-check', action='store_true',
                    help='跳过 5-TOC 严格校验（仅用于从历史 tag 打回滚包，如 pre-m5 只有 1 个 TOC）')
    a = ap.parse_args(argv[1:])
    root = os.path.abspath(a.root)

    if a.verify:
        zp = os.path.abspath(a.verify)
        return verify(zp, os.path.dirname(zp))

    out_dir = os.path.abspath(a.out or os.path.join(root, 'dist'))
    version = a.version or read_version(root)
    if not re.match(r'^\d+(\.\d+)+$', version or ''):
        print('版本号非法: %r（应取 TOC 的 ## Version 或显式传入）' % version)
        return 1
    return build(root, out_dir, version, a.label, toc_check=not a.no_toc_check)


if __name__ == '__main__':
    sys.exit(main(sys.argv))
