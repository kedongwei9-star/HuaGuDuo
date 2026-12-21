# 第三方组件声明（THIRD PARTY NOTICES）

本仓库整体以 GNU General Public License v3.0 发布（见 [LICENSE](LICENSE)）。下列第三方组件随本插件一起分发，其版权归原作者所有，许可证条款如下。

## 1. LibStub

- 路径：`Libs/LibStub/LibStub.lua`
- 版本：MAJOR `LibStub`，MINOR 2（文件头 `$Id: LibStub.lua 103 2014-10-16`）
- 许可证：**Public Domain**（源文件头原文：「LibStub is hereby placed in the Public Domain」）
- 作者/致谢：Kaelten, Cladhaire, ckknight, Mikk, Ammo, Nevcairiel, joshborke

Public Domain 与 GPL-3.0 兼容，可随本仓库再分发。

## 2. LibCustomGlow-1.0

- 路径：`Libs/LibCustomGlow-1.0/`
- 许可证：**MIT License**，Copyright (c) 2022 Benjamin Staneck
- 该库包含 Hendrick "nevcairiel" Leppkes 的 LibButtonGlow-1.0 代码，同样以 MIT 发布
- 许可证全文与版权声明保留在 `Libs/LibCustomGlow-1.0/LICENSE`，**分发时不得删除该文件**

MIT 与 GPL-3.0 兼容。该库保持 MIT 许可，不被本仓库的 GPL-3.0 覆盖。

## 3. 循环（APL）数据来源

`client/vanilla` 等客户端快照分支的文件头注释与 README 中标注了循环数据的参考来源，主要包括：

- **Hekili**（含 Hekili 的 MoP 分支）——GNU General Public License v3.0
- **wowsims**（`wowsims/tbc`、`wowsims/classic` 等）——MIT License，Copyright (c) wowsims team

两者均与 GPL-3.0 兼容。若你重新分发这些分支，请保留相应出处说明。

## 4. API 事实库（不在本仓库内分发）

`tools/` 下的脚本会在本地从 Blizzard 生成式 API 文档与客户端二进制生成 API 事实数据，产物不入库、不随本仓库分发。
