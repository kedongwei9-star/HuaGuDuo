# HuaGuDuo 同步脚本的本机路径配置模板
# 用法：复制本文件为 sync.config.ps1（已被 .gitignore 忽略），把下面四个值
#       改成本机 World of Warcraft 安装下对应客户端的根目录（即包含
#       Interface、WTF、WowClassic.exe 的那一层），不要带 Interface\AddOns。
#
# 例：若客户端在  C:\Games\World of Warcraft\_classic_\Interface\AddOns\HuaGuDuo
#     则 titan/mop/tbc/vanilla 里对应的值应为  C:\Games\World of Warcraft\_classic_

$ClientDirs = @{
    titan   = 'C:\Path\To\World of Warcraft\_classic_titan_'   # Interface 38002
    mop     = 'C:\Path\To\World of Warcraft\_classic_'         # Interface 50504
    tbc     = 'C:\Path\To\World of Warcraft\_anniversary_'     # Interface 20506
    vanilla = 'C:\Path\To\World of Warcraft\_classic_era_'     # Interface 11509
}
