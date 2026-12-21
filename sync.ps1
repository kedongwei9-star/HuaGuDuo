# HuaGuDuo 客户端目录导出脚本
# 从指定分支导出到对应客户端 AddOns 目录。
#
# 客户端目录不写在本脚本里：先把 sync.config.example.ps1 复制成 sync.config.ps1
# （该文件已被 .gitignore 忽略），按本机安装位置填写 $ClientDirs 后再执行。
#
# 用法：
#   .\sync.ps1 -Target mop                     # 只预览（不会写文件）
#   .\sync.ps1 -Target mop -Apply              # 真正写入
#   .\sync.ps1 -Target tbc -Ref client/tbc -Apply
#   .\sync.ps1 -List                           # 列出可用目标
#
# 注意：四个客户端的内容本身不同（见 PROCESS.md 第 0 节），用 main 覆盖
#       client/* 客户端目录会破坏该客户端的功能集合，覆盖前务必先预览。

[CmdletBinding()]
param(
    [ValidateSet('titan', 'mop', 'tbc', 'vanilla')]
    [string]$Target,
    [string]$Ref,
    [switch]$Apply,
    [switch]$List
)

$Repo = $PSScriptRoot

$ConfigPath = Join-Path $Repo 'sync.config.ps1'
if (-not (Test-Path -LiteralPath $ConfigPath)) {
    Write-Host "未找到 sync.config.ps1。"
    Write-Host "请先复制模板并填写本机客户端根目录："
    Write-Host "  Copy-Item sync.config.example.ps1 sync.config.ps1"
    return
}
. $ConfigPath

if (-not $ClientDirs -or $ClientDirs.Count -eq 0) {
    Write-Host "sync.config.ps1 里没有定义 `$ClientDirs，请参照 sync.config.example.ps1 填写。"
    return
}

$Map = [ordered]@{
    titan   = @{ Dir = (Join-Path $ClientDirs.titan   'Interface\AddOns\HuaGuDuo'); Ref = 'main' }
    mop     = @{ Dir = (Join-Path $ClientDirs.mop     'Interface\AddOns\HuaGuDuo'); Ref = 'client/mop' }
    tbc     = @{ Dir = (Join-Path $ClientDirs.tbc     'Interface\AddOns\HuaGuDuo'); Ref = 'client/tbc' }
    vanilla = @{ Dir = (Join-Path $ClientDirs.vanilla 'Interface\AddOns\HuaGuDuo'); Ref = 'client/vanilla' }
}

if ($List -or -not $Target) {
    Write-Host '可用目标：'
    foreach ($k in $Map.Keys) {
        $branch = if ($Ref) { $Ref } else { $Map[$k].Ref }
        Write-Host ("  {0,-8} ref={1,-14} -> {2}" -f $k, $branch, $Map[$k].Dir)
    }
    if (-not $Target) { Write-Host "`n请用 -Target <titan|mop|tbc|vanilla> 指定目标。"; return }
}

$entry  = $Map[$Target]
$branch = if ($Ref) { $Ref } else { $entry.Ref }
$dest   = $entry.Dir

Write-Host ("目标 {0}  分支 {1}" -f $Target, $branch) -ForegroundColor Green
Write-Host ("目录 {0}" -f $dest)

if ($Apply) {
    Write-Host '模式：执行导出（会写入目标目录）' -ForegroundColor Yellow
} else {
    Write-Host '模式：仅预览（加 -Apply 才会写入）' -ForegroundColor Cyan
}

# 仓库自身就是 titan 的工作区，无需导出
if ($Target -eq 'titan' -and $branch -eq 'main') {
    Write-Host "`n该目录就是本仓库工作区，直接 git status 查看：`n"
    git -C $Repo status --short
    return
}

$tmp = Join-Path $env:TEMP ("hgd-export-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp -Force | Out-Null
$zip = Join-Path $tmp 'export.zip'
$out = Join-Path $tmp 'out'

try {
    & git -C $Repo archive --format=zip -o $zip $branch
    if ($LASTEXITCODE -ne 0) { throw "git archive 失败：分支 $branch 不存在？" }

    Expand-Archive -LiteralPath $zip -DestinationPath $out -Force

    # git archive 解开后时间戳都是当前时间，会让 robocopy 误判为“更新”而全量重拷。
    # 内容完全相同的文件，把导出件时间戳对齐成目标文件时间，只保留真实差异。
    Get-ChildItem -LiteralPath $out -Recurse -File -Force | ForEach-Object {
        $rel = $_.FullName.Substring($out.Length + 1)
        $tgt = Join-Path $dest $rel
        if (Test-Path -LiteralPath $tgt) {
            if ((Get-FileHash -LiteralPath $tgt -Algorithm SHA256).Hash -eq (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash) {
                $_.LastWriteTimeUtc = (Get-Item -LiteralPath $tgt).LastWriteTimeUtc
            }
        }
    }

    $roboArgs = @(
        $out, $dest, '/MIR', '/NJH', '/NP',
        '/XD', '.git', 'Logs', 'logs', '.vscode', '.idea',
        '/XF', '*.log', '*.tmp', '*.bak', 'Thumbs.db', 'desktop.ini'
    )
    if ($Apply) {
        $roboArgs += @('/NFL', '/NDL')
    } else {
        $roboArgs += @('/L')
    }

    & robocopy.exe @roboArgs | Out-Host
    if ($LASTEXITCODE -ge 8) { throw "robocopy 失败，退出码 $LASTEXITCODE" }

    Write-Host "`n完成。" -ForegroundColor Green
}
finally {
    if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue }
}
