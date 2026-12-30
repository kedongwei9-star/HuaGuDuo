<p align="center">
  <img src="docs/assets/icon.png" width="256" alt="花咕朵 HuaGuDuo 插件图标">
  <br>
  <sub>上图是花咕朵 HuaGuDuo 的插件图标（金环猫头鹰 + 莲花纹样）</sub>
</p>

# 花咕朵输出助手（HuaGuDuo）

《魔兽世界》怀旧系客户端的技能循环提示插件：按当前专精加载对应的 `APL_*.lua` 循环数据，在面板与 HUD 上给出「下一个该按哪个技能」的推荐，并附带爆发 / 冷却 / 资源相关的辅助显示。

插件只提示、不代打：不模拟点击、不调用 `CastSpellByName`、不自动选目标（见 [contracts/ui_api.md](contracts/ui_api.md) 第 7 节红线）。

## 支持哪些客户端

四个客户端通用**一套源码、一个安装包**（2026-12-29 M5 起，单包多端）：包内放 5 个 TOC，客户端按自身版本自动挑一个加载，APL 循环数据按端裁剪。

| 客户端 | 安装目录 | Interface | 使用的 TOC | 循环数据 |
| --- | --- | --- | --- | --- |
| 泰坦（Titan）3.80.2 | `_classic_titan_\Interface\AddOns\HuaGuDuo` | 38002 | `HuaGuDuo_Wrath.toc` | `APL\titan\`（30 专精） |
| 熊猫人之谜 5.5.4 | `_classic_\Interface\AddOns\HuaGuDuo` | 50504 | `HuaGuDuo_Mists.toc` | `APL\mop\`（34 专精） |
| 燃烧的远征 2.5.6 | `_anniversary_\Interface\AddOns\HuaGuDuo` | 20506 | `HuaGuDuo_TBC.toc` | `APL\tbc\`（27 专精） |
| 经典旧世 1.15.9 | `_classic_era_\Interface\AddOns\HuaGuDuo` | 11509 | `HuaGuDuo_Vanilla.toc` | `APL\vanilla\`（20 专精） |
| 兜底（未识别的版本） | — | `11509,20506,38002,50504` | `HuaGuDuo.toc` | 四端全量 |

当前版本 **5.0.0**：五个 TOC 的 `## Version` 与安装包名（`HuaGuDuo-5.0.0.zip`）一致。
旧 `client/*` 分支只读归档，只在 `main` 主线维护（历史差异见 [PROCESS.md](PROCESS.md) 第 0 节）。

## 安装

1. 取得安装包 `HuaGuDuo-5.0.0.zip`（或本仓库 `refactor/unified` 分支的代码）。
2. 解压后把 `HuaGuDuo` 整个文件夹放进客户端的 `Interface\AddOns\`，最终路径形如 `Interface\AddOns\HuaGuDuo\HuaGuDuo.toc`。
3. 文件夹必须叫 `HuaGuDuo`，压缩包解压后的根目录不能多一层嵌套。
4. 进游戏后 `/reload`（或重启客户端）。

第三方库已内嵌在 `Libs\`，不需要额外安装。

## 命令

| 命令 | 作用 |
| --- | --- |
| `/hgd`、`/ly` | 打开设置面板（六页；`/hgd classic` 打开保留一版的经典四页签面板） |
| `/hgd help` | 打印全部子命令 |
| `/hgd diag` / `detect` / `data` / `status` / `rec` / `mech` / `cd` | 专精诊断、施放对比、数据诊断、实时状态、推荐刷新记录、机制诊断、冷却圈判定 |
| `/hgd test`、`/hgd test w` | 查看 APL 状态、监控推荐 10 秒 |
| `/hgd export`、`/hgd import <串>` | 导出 / 导入设置串 |
| `/hgd sound [on\|off]` | 推荐提示音（斩杀 / 爆发 / 资源溢出，默认关闭） |
| `/hgd voice status\|list\|test [音色] [技能名]\|stop` | 技能朗读出口（`/hgd tts` 同义）：状态 / 预设列表 / 试听（≤2.5s）/ 停止 |
| `/hgd evalfloor <ms>` | 空闲求值下限 |
| `/hgd apl list`、`/hgd apl use <id>`、`/hgd apl delete <id>` | 查看 / 切换 / 删除外部导入的 APL 方案 |
| `/hgd shadow start [WA区域名]`、`stop`、`report`、`status` | 影子双跑对照 |
| `/hgd ab on\|off\|report` | 真机 A/B 对照 |

## 配置与存档

- 设置面板默认六页：**常用 / 循环与推荐 / HUD 显示 / 语音播报 / 治疗与驱散 / 高级与诊断**，
  左导航 + 可滚动内容，顶部支持中文 / 英文 / 拼音首字母搜索；常用页为可增删改的置顶项（默认 10 个）。
- 经典四页签面板（基本 / 显示 / 输出 / 治疗）保留一版：高级与诊断页的「经典设置入口」或 `/hgd classic`，
  两套界面共用同一份设置键注册表、存档与即时生效出口。
- 存档变量：`HuaGuDuoDB`（SavedVariables）。
- 面板上的设置可用 `/hgd export` 导出成字符串、`/hgd import <串>` 导入。
- 外部 APL 方案通过 `/hgd apl` 命令组管理，格式契约见 [contracts/apl_schema.md](contracts/apl_schema.md)。

## 依赖

| 库 | 位置 | 许可证 |
| --- | --- | --- |
| LibStub（MAJOR `LibStub`，MINOR 2） | `Libs\LibStub\LibStub.lua` | Public Domain（源文件头声明） |

- `Libs\` 视为只读：不手改，升级时整份替换并记录版本。

## 目录结构

| 路径 | 内容 |
| --- | --- |
| `HuaGuDuo.toc` | 接口号、版本、加载顺序 |
| `Core\` | `Compat.lua`（跨端兼容层，最先加载）、`APLEnv.lua`（APL 运行环境）、`Engine.lua`、`AuraQuery.lua`、`Executor.lua` |
| `Data\` | `BossLibrary.lua`（首领时间轴）、`BurstPolicy.lua` / `Mechanism.lua`（爆发与机制判定），均为纯数据/只读判定 |
| `APL\` | `APL_Loader.lua` / `APL_Importer.lua` / `APL_ImportDecode.lua` 三个入口 + 按客户端分池的专精循环数据 |
| `APL\titan\` `APL\mop\` `APL\tbc\` `APL\vanilla\` | 四端各自的 `APL_<职业><专精>.lua`（一专精一文件，装载器只挂本端那一池） |
| `UI\` | `Settings6.lua` 六页设置面板（默认）、`UI.lua` 主面板与经典设置页、`HudManager.lua` HUD 调度层（唯一宿主）、`Voice.lua` 技能朗读播放器 |
| `Media\` | 面板与 HUD 贴图（九宫格窗框、蚀刻边框、徽记、图标 logo） |
| `Libs\` | 内嵌第三方库（LibStub） |
| `contracts\` | 引擎 / UI / APL / 遥测接口契约 |
| `tools\` | API 静态检查、兼容层冒烟、核心/APL 逐拍对拍、UI 加载冒烟脚本 |
| `LICENSE` / `THIRD_PARTY_NOTICES.md` | 许可证与第三方组件声明 |
| `CONTRIBUTING.md` / `DEVELOPMENT.md` / `ROADMAP.md` / `SPEC_OWNERS.md` | 贡献流程、开发指南、路线图、专精认领表 |

## 开发与提交

仓库规范见 [PROCESS.md](PROCESS.md)：一次改动一个提交、模块化提交信息、改动必须实机验证。部署到各客户端目录用 `sync.ps1`（默认只预览，加 `-Apply` 才写入）。脚本不含任何本机路径，先把配置模板复制一份并填写客户端根目录：

```powershell
Copy-Item sync.config.example.ps1 sync.config.ps1   # 填写本机 World of Warcraft 各客户端根目录
.\sync.ps1 -Target mop            # 预览
.\sync.ps1 -Target mop -Apply     # 写入
```

静态检查（事实库需先生成本地数据，产物不入库。`docs/` 不在仓库里，直接跑 `api_static_check.js` 会因缺 `api_facts.json` 报 `ENOENT`）：

```powershell
node tools/build_api_factbase.js --client-dir "<客户端根目录>"
node tools/api_static_check.js
```

## 参与共建

- **专精认领表**：[SPEC_OWNERS.md](SPEC_OWNERS.md) —— 30 个专精各自的状态、认领人和主文件路径（数量按本分支实际存在的 `APL_*.lua` 统计，欢迎认领）。
- **怎么本地跑、改一个技能推荐要动哪些文件、怎么验证不回归**：[DEVELOPMENT.md](DEVELOPMENT.md)。
- **接下来做什么**：[ROADMAP.md](ROADMAP.md)，近/中/长三档，标「欢迎认领」的条目可以直接开工。
- 用法疑问、循环讨论、专精认领请到 [Discussions](https://github.com/kedongwei9-star/HuaGuDuo/discussions) 发帖；缺陷与新功能请按 issue 模板提交，这样才容易被复现和合并。

## 许可证

GNU General Public License v3.0，全文见 [LICENSE](LICENSE)。

- 允许他人通过 Pull Request 提交修改，合并与否由仓库作者决定（见 [CONTRIBUTING.md](CONTRIBUTING.md)）。
- 任何分发的修改版本或衍生作品必须以 GPL-3.0 开源。
- 内嵌的 LibStub（Public Domain）的版权归属与许可证、以及随包语音的生成管线与授权记录见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
