# 第三方组件声明（THIRD PARTY NOTICES）

本仓库整体以 GNU General Public License v3.0 发布（见 [LICENSE](LICENSE)）。下列第三方组件随本插件一起分发，其版权归原作者所有，许可证条款如下。

## 1. LibStub

- 路径：`Libs/LibStub/LibStub.lua`
- 版本：MAJOR `LibStub`，MINOR 2（文件头 `$Id: LibStub.lua 103 2014-10-16`）
- 许可证：**Public Domain**（源文件头原文：「LibStub is hereby placed in the Public Domain」）
- 作者/致谢：Kaelten, Cladhaire, ckknight, Mikk, Ammo, Nevcairiel, joshborke

Public Domain 与 GPL-3.0 兼容，可随本仓库再分发。

> [2026-12-30 总览修复] `LibCustomGlow-1.0` 与其唯一调用方 `UI/Glow.lua` 全树零调用（就绪呼吸灯下线后已无调用方），
> 已从 5 个 TOC 摘除并从仓库删除，**不再随包分发**，故本节撤下该库的 MIT 声明。
> 历史版本可回溯 `1b82616:Libs/LibCustomGlow-1.0/LICENSE`。

## 2. 循环（APL）数据来源

`client/vanilla` 等客户端快照分支的文件头注释与 README 中标注了循环数据的参考来源，主要包括：

- **Hekili**（含 Hekili 的 MoP 分支）——GNU General Public License v3.0
- **wowsims**（`wowsims/tbc`、`wowsims/classic` 等）——MIT License，Copyright (c) wowsims team

两者均与 GPL-3.0 兼容。若你重新分发这些分支，请保留相应出处说明。

## 3. 附加媒体素材（已撤下）

> [2026-12-31] 本包只随带 `Media/*.tga` 贴图与 `Libs/` 内嵌库，不再分发任何附加媒体文件，
> 构建期也不依赖合成/编码类外部工具。原「附加媒体」一节的体积表、生成管线与授权待补结论
> 一并撤下；历史版本可回溯 `dc6c070` 的本文件。当前包内该类文件数为 0
> （打包与门禁脚本会逐文件复算，出现即判失败）。

## 4. API 事实库（不在本仓库内分发）

`tools/` 下的脚本会在本地从 Blizzard 生成式 API 文档与客户端二进制生成 API 事实数据，产物不入库、不随本仓库分发。
