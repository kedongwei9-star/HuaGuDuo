# 第三方组件声明（THIRD PARTY NOTICES）

本分支是以 HuaGuDuo 客户端快照形式发布的版本，整体以 GNU General Public License v3.0 发布（见 [LICENSE](LICENSE)）。

## 内嵌第三方库

本分支**不内嵌**第三方库。相关代码对 LibCustomGlow-1.0 为可选依赖：

- **LibCustomGlow-1.0** —— MIT License，Copyright (c) 2022 Benjamin Staneck；包含 Hendrick "nevcairiel" Leppkes 的 LibButtonGlow-1.0 代码（同为 MIT）。库缺失时本插件降级为纹理闪烁，不会报错。MIT 与 GPL-3.0 兼容，该库不被本分支的 GPL-3.0 覆盖。

## 循环（APL）数据来源

本分支文件头注释与 [`README.md`](README.md) 中标注了循环数据与法术 ID 的参考来源，主要包括：

- **Hekili**（含各客户端分支的 Hekili fork）—— GNU General Public License v3.0
- **wowsims**（`wowsims/tbc`、`wowsims/classic` 等）—— MIT License，Copyright (c) wowsims team

两者均与 GPL-3.0 兼容，可随本分支再分发；重新分发时请保留相应出处说明。
