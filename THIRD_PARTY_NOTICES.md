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

## 3. 随包语音（技能朗读音频）

插件不能调用系统 TTS、也不能运行期合成语音，因此技能朗读音频是**构建期离线合成**的成品，随包放在
`Media/Voice/<voice>/<volume>/<hash>.mp3`，运行期只按索引查表 `PlaySoundFile`。

### 3.1 随包规模（可复算）

| 项 | 数值 | 复算方式 |
| --- | --- | --- |
| 语音文件 | **4,851** 个 mp3（539 个技能名 × 3 音色 × 3 音量档） | `find Media/Voice -name '*.mp3' \| wc -l`；`python3 tools/check_voice.py` |
| 音频总量 | 7.31 MB（红线 8 MB） | `du -sb Media/Voice`；`docs/qa/voice_manifest.txt` |
| 音色 | 3 档已安装：`female_calm` 女声沉稳 / `female_bright` 女声明亮 / `male_calm` 男声沉稳；另有 3 个"音色位"只有元数据（未安装，无音频） | `Data/VoiceIndex.lua` 的 `voices`（生成物，运行期唯一来源；`installed=false` 即未安装） |
| 音量 | 3 档：`low` −9 dB / `mid` −3 dB / `high` 0 dB | `Data/VoiceIndex.lua` 的 `volumes`；`docs/qa/voice_manifest.txt` |
| 编码 | mp3 单声道 16000 Hz 8 kbps（去首尾静音） | `tools/gen_voice.py` 的 ffmpeg 参数 |

### 3.2 合成管线（仓库内可查）

1. `tools/gen_voice.py` 从四端 APL 数据提取"可被推荐的技能名"（动作行第三列、宏内 `/cast`|`/use` 名、
   治疗显示名表、`tools/voice_extra.txt` 手工补充），同一名字跨端去重；
2. 构建机用 `espeak-ng`（脚本注释记录为 piper 发行包内自带的 **espeak-ng 1.52**，`cmn` 普通话变体 +
   音高参数）逐名合成 wav，再用 `ffmpeg`（`libmp3lame`）按三档增益编码成 mp3；
3. 生成 `Data/VoiceIndex.lua`（名字 → 10 位哈希）与 `docs/qa/voice_manifest.txt`（数量/体积/参数清单）。
   两者都是生成物，不手改；
4. `tools/check_voice.py` 校验索引与磁盘文件一一对应、无孤立 mp3、总量 ≤8 MB，并复算"可推荐技能名"是否全覆盖。

### 3.3 授权与来源记录

- **语音内容来源**：由上述离线 TTS 管线从**仓库内 APL 技能名文本**合成，不含任何第三方录音素材。
- **未安装音色位**：`alliance_king` / `horde_war_song` / `neutral_time` 只有元数据（`installed=false`），
  本包不带音频、不伪造音频；设置页显式标"未安装"并禁用试听，绝不静默回落基础音色。
  可选音色包清单与授权边界见 `docs/qa/voice-packs.md`（不使用/克隆暴雪 NPC 或演员声音）。
- **生成工具**：`espeak-ng` 与 `ffmpeg` 只在构建机使用，**不随包分发**（`tools/` 不进安装包）。
- **许可结论**：`espeak-ng` 及其语音数据的许可证文本、以及"合成音频的再分发授权"结论，
  **仓库内没有留档记录 → 来源记录待补**。在补齐前，本仓库不对这批 mp3 主张任何第三方许可证条款，
  也不声称其已通过某一许可证审核；如需对外分发，请先补齐该记录（建议在构建机留存 espeak-ng 版本、
  其 LICENSE 原文与语音数据目录的许可说明）。
- 该批音频随本仓库整体以 GPL-3.0 分发（与插件其余部分一致），但不改变上述"工具/语音数据授权待补"的事实。

## 4. API 事实库（不在本仓库内分发）

`tools/` 下的脚本会在本地从 Blizzard 生成式 API 文档与客户端二进制生成 API 事实数据，产物不入库、不随本仓库分发。
