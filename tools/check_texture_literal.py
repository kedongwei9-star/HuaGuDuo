#!/usr/bin/env python3
"""纯色贴图字面量门禁（fix/real-client-render，2027-01-02 实机修复配套）。

背景（实机现象）：设置面板整块纯绿。根因是 `SetTexture(r, g, b, a)` 这种把**数字当贴图**
的旧写法：旧客户端会画成纯色底，当前客户端把它当"贴图路径为空/缺失"，回退成纯绿方块，
于是整个面板背景变绿（文字/控件仍正常，所以只看代码不容易发现）。

规则（运行期产品代码）：
  1) 纯色底一律 `SetTexture("Interface\\\\Buttons\\\\WHITE8X8")` + `SetVertexColor(r, g, b, a)`；
  2) 因此 `SetTexture(` 后面紧跟**数字**（含负数、小数）或 `cv(` 即判失败；
  3) 文件贴图（路径字符串、变量、函数返回的贴图名，例如 `SetTexture(HuaGuDuo.hdIcon(x))`）合法；
  4) 注释里的示例不算（先剥注释再扫）：文档里写旧写法是"说明"，不是产品代码。

扫描范围：仓库根 `*.lua` + `Core/`、`UI/`、`Data/`、`APL/`（即会进安装包的产品代码）。
`Libs/`（内嵌第三方，只读整份替换）与 `tools/`（门禁与离线桩）不在本门禁口径内。

用法：
  python3 tools/check_texture_literal.py                   # 0 通过 / 1 失败
  python3 tools/check_texture_literal.py --negative all    # 负向对照（三种注入）
"""
import argparse
import os
import re
import shutil
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
RUNTIME_DIRS = ['Core', 'UI', 'Data', 'APL']
SKIP_DIRS = {'.git', '__pycache__', 'dist', 'Libs', 'tools'}
# `SetTexture(` 后跟数字(含负号/小数点)或 cv( → 纯色字面量
BAD_RE = re.compile(r'SetTexture\s*\(\s*(?:-?\d|\.\d|cv\s*\()')
GOOD_WHITE = 'Interface\\\\Buttons\\\\WHITE8X8'

problems = []


def bad(msg):
    problems.append(msg)


def strip_comments(text):
    """把 -- / --[[ ]] 注释换成换行，保留行号；字符串字面量原样保留。"""
    out = []
    i, n = 0, len(text)
    while i < n:
        ch = text[i]
        if ch in ('"', "'"):
            quote = ch
            j = i + 1
            while j < n:
                if text[j] == '\\':
                    j += 2
                    continue
                if text[j] == quote:
                    j += 1
                    break
                if text[j] == '\n':
                    break
                j += 1
            out.append(text[i:j])
            i = j
            continue
        if text.startswith('--', i):
            m = re.match(r'--\[(=*)\[', text[i:])
            if m:
                close = ']' + m.group(1) + ']'
                k = text.find(close, i + m.end())
                end = n if k < 0 else k + len(close)
                out.append('\n' * text.count('\n', i, end))
                i = end
                continue
            k = text.find('\n', i)
            i = n if k < 0 else k
            continue
        out.append(ch)
        i += 1
    return ''.join(out)


def lua_files(root):
    files = []
    for name in sorted(os.listdir(root)):
        p = os.path.join(root, name)
        if os.path.isfile(p) and name.endswith('.lua'):
            files.append(p)
    for d in RUNTIME_DIRS:
        base = os.path.join(root, d)
        if not os.path.isdir(base):
            continue
        for dirpath, dirnames, filenames in os.walk(base):
            dirnames[:] = sorted(x for x in dirnames if x not in SKIP_DIRS)
            for name in sorted(filenames):
                if name.endswith('.lua'):
                    files.append(os.path.join(dirpath, name))
    return files


def check(root):
    del problems[:]
    scanned = 0
    for path in lua_files(root):
        rel = os.path.relpath(path, root).replace(os.sep, '/')
        try:
            text = open(path, encoding='utf-8', errors='replace').read()
        except OSError as exc:
            bad('%s: 读取失败 (%s)' % (rel, exc))
            continue
        scanned += 1
        for lineno, line in enumerate(strip_comments(text).split('\n'), 1):
            if BAD_RE.search(line):
                bad('%s:%d 纯色底用了 SetTexture 字面量（会被当缺失贴图回退成纯绿）: %s'
                    % (rel, lineno, line.strip()))
    check.scanned = scanned
    return not problems


def negative(case):
    """在独立临时树里注入/放入样例，断言本门禁的判定符合预期。"""
    tmp = tempfile.mkdtemp(prefix='hgd-negtex-')
    try:
        os.makedirs(os.path.join(tmp, 'UI'))
        legal = os.path.join(tmp, 'UI', 'Legal.lua')
        open(legal, 'w', encoding='utf-8').write(
            'local t = f:CreateTexture(nil, "BACKGROUND")\n'
            't:SetTexture("%s")\n'
            't:SetVertexColor(0.05, 0.06, 0.08, 0.96)\n'
            'local u = f:CreateTexture(nil, "ARTWORK")\n'
            'u:SetTexture(HuaGuDuo.hdIcon("x"))\n'
            '-- 历史写法: t:SetTexture(0, 0, 0, 0.5) 只是在注释里说明, 不算产品代码\n'
            % GOOD_WHITE)
        ok_legal = check(tmp)
        if case == 'legal':
            return ok_legal, '合法用法(WHITE8X8+顶点色/文件贴图/注释示例)判定=%s' % (
                '通过(期望)' if ok_legal else '失败(不符)')
        inject = {
            'literal': 'local v = f:CreateTexture(nil, "BACKGROUND")\nv:SetTexture(0, 0, 0, 0.55)\n',
            'cv': 'local w = f:CreateTexture(nil, "BORDER")\nw:SetTexture(cv(C.accent))\n',
            'float': 'local z = f:CreateTexture(nil, "BORDER")\nz:SetTexture(0.5, 0.5, 0.5, 0.1)\n',
        }[case]
        open(os.path.join(tmp, 'UI', 'Bad.lua'), 'w', encoding='utf-8').write(inject)
        ok_bad = not check(tmp)
        return (ok_legal and ok_bad), '注入后判定=%s' % ('失败(期望)' if ok_bad else '通过(不符)')
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


CASES = ['legal', 'literal', 'cv', 'float']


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
            print('  %-8s %s  %s' % (c, '负向对照成立' if ok else '负向对照不成立', why))
            if not ok:
                fails += 1
        print('负向对照：%d/%d 成立' % (len(cases) - fails, len(cases)))
        return 0 if fails == 0 else 1
    ok = check(ROOT)
    if ok:
        print('纯色贴图字面量校验：通过（%d 个产品 .lua 文件，0 处 SetTexture(数字/cv()）'
              % getattr(check, 'scanned', 0))
        return 0
    print('纯色贴图字面量校验：失败 %d 处（改用 SetTexture("Interface\\\\Buttons\\\\WHITE8X8") '
          '+ SetVertexColor(r,g,b,a)）' % len(problems))
    for p in problems[:40]:
        print('  - ' + p)
    return 1


if __name__ == '__main__':
    sys.exit(main(sys.argv))
