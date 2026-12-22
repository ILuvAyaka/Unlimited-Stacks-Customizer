# Unlimited Stacks Customizer (Minecraft ~26.2)

<div align="center">

[![Minecraft](https://img.shields.io/badge/Minecraft-~26.2-brightgreen.svg?logo=minecraft)](https://www.minecraft.net/)
[![Fabric](https://img.shields.io/badge/Modloader-Fabric-blue.svg?logo=fabric)](https://fabricmc.net/)
[![PowerShell](https://img.shields.io/badge/Platform-PowerShell_5.1%2B-5391FE.svg?logo=powershell)](https://learn.microsoft.com/powershell/)
[![License: MITNC-1.0](https://img.shields.io/badge/License-MITNC--1.0-yellow.svg)](LICENSE)

**无需 Java 编译环境，一键自由定制 Minecraft 物品与容器的最大堆叠上限。**  
*A lightweight, zero-dependency bytecode patcher for the Minecraft "Unlimited Stacks Mod".*

[English](#english-documentation) | [简体中文](#简体中文说明)

</div>

---

<a name="简体中文说明"></a>

## 📖 简介

在原版 Minecraft（对应 `~26.2`，即 `26.2.x`）中，物品组件系统的默认堆叠上限最大被限制在 **99**。虽然优秀的社区模组 **[Unlimited Stacks Mod](https://modrinth.com/mod/unlimited-stacks-mod)**（由 HarryTheeWizard 开发）将堆叠上限提升到了 21 亿（`Integer.MAX_VALUE`），但由于其数值直接**硬编码在类字节码中**且未提供配置文件，玩家和整合包作者无法自由设定想要的堆叠上限（例如设定为常见的 999、1000、65535 或 1,000,000）。

**Unlimited Stacks Customizer** 是一个专为该模组（已针对 `1.0.3` 验证）打造的轻量级自动化修补工具。它直接在二进制级别解析 Jar 包中的常量池（Constant Pool），安全无损地将堆叠上限替换为你所指定的任何正整数，并自动完成文件备份与版本重命名。

---

> [!WARNING]
>
> ### ⚠️ 重要安全警告：调低堆叠上限会导致超出部分的物品消失！
>
> **实测证实**：若现有存档中已存在超过新上限的大堆叠物品（例如箱子里堆叠了 3000 个物品），**直接调低模组上限（例如降为 1000）并进入游戏，超出新上限的物品将会消失！**
>
> **安全降级操作流程：**
>
> 1. **第一步（必须）**：在修改模组前，完整备份你的世界存档（`saves/你的存档`）。
> 2. **第二步**：进入游戏，将所有超过目标新上限的大堆叠物品**提前手动分摊到多个空箱子/背包格子中**，确保没有单格数量超过新上限。
> 3. **第三步**：保存并完全退出游戏后，再运行本脚本降低模组上限。

---

## 📥 前置准备：获取原版模组

> [!NOTE]
> **关于原模组的分发说明**：  
> 出于对原作者版权、劳动成果与下载量统计的尊重，**本仓库仅提供补丁与定制工具，不直接附带或分发原模组的二进制 Jar 文件**。

在运行本修补工具前，请先前往官方渠道下载原版模组：

1. **前往 Modrinth 官方页面下载原版 Mod**：  
   👉 **[Unlimited Stacks Mod on Modrinth (by HarryTheeWizard)](https://modrinth.com/mod/unlimited-stacks-mod)**
2. 将下载到的模组文件（如 `unlimited-stacks-mod-1.0.3.jar`）直接放置在**本工具同级目录**下（脚本会优先在自身所在目录自动检测该文件）。
3. 如需指定其他目录下的模组，也可在执行命令时使用 `-JarPath` 参数。

---

## ✨ 核心特性

- 🎯 **自由定制上限**：突破原版 99 限制，可设定为任意正整数（如 `500`、`999`、`1000`、`65535`、`1,000,000` 等）；超过推荐安全极值 `1,073,741,823` 时会发出溢出风险提醒。
- 🛡️ **安全双向标注、备份与原子写入**：
  - 先单次扫描校验模组 ID/版本与全部目标类常量池，再写入同目录临时文件，全部成功后才替换目标文件，避免中途出错损坏原 Jar。
  - 修改前自动备份原文件，并在备份文件名中标注原上限数值（如 `...-limit-2147483647.jar.bak`）；若已有内容不同的同名历史备份，会自动追加时间戳，绝不静默覆盖。
  - 修改后自动重命名为带上限标记的新文件名（如 `...-limit-1000.jar`），并锚定末尾避免重复追加或误伤文件名；目标文件已存在时默认中止，防止误删。
- ⚡ **零环境依赖**：纯 Windows 原生 PowerShell 5.1+ 与 .NET 驱动，无需安装 JDK、Fabric Loom、Gradle 或任何编译工具链（运行 Minecraft 26.2 游戏本体仍需 Java 25）。
- 📝 **元数据同步更新**：以标准无 BOM UTF-8 格式同步更新 Jar 内 `fabric.mod.json` 的描述文本（固定使用 `InvariantCulture` 数字格式），游戏内 Mod 菜单可正确显示具体上限。
- 🛡️ **耐久物品原生保护**：模组内部保留了耐久度检测逻辑，武器、工具、防具等装备不会被修改堆叠，依然保持 1 个/堆。

---

## 🚀 快速上手

> [!TIP]
> 若 Windows 默认的 PowerShell 执行策略拦截了脚本运行，可先执行 `Unblock-File .\Modify-StackLimit.ps1`，或使用以下方式临时绕过策略运行：
> ```powershell
> powershell -ExecutionPolicy Bypass -File .\Modify-StackLimit.ps1 1000
> ```

### 1. 查看当前模组的堆叠上限

确保原版模组 Jar 已放在脚本同级目录下，运行：

```powershell
.\Modify-StackLimit.ps1
```

*输出示例：*

```text
=== Unlimited Stacks Mod: 读取当前设置 ===
模组文件: unlimited-stacks-mod-1.0.3.jar
模组信息: unlimited_stacks_mod v1.0.3
  [UnlimitedStacksMod.class] -> 2,147,483,647 (0x7FFFFFFF)
  [ContainerMixin.class] -> 2,147,483,647 (0x7FFFFFFF)
  [ItemStackMixin.class] -> 2,147,483,647 (0x7FFFFFFF)
  [ExtraCodecsMixin.class] -> 2,147,483,647 (0x7FFFFFFF)
```

### 2. 修改上限为目标数值（例如 1000）

```powershell
.\Modify-StackLimit.ps1 1000
```

*输出示例：*

```text
=== Unlimited Stacks Mod: 开始修改堆叠上限 ===
当前文件: unlimited-stacks-mod-1.0.3.jar
新上限值: 1,000 (0x000003E8)
  [已修改] UnlimitedStacksMod.class: 2,147,483,647 -> 1,000
  [已修改] ContainerMixin.class: 2,147,483,647 -> 1,000
  [已修改] ItemStackMixin.class: 2,147,483,647 -> 1,000
  [已修改] ExtraCodecsMixin.class: 2,147,483,647 -> 1,000
  [已更新] fabric.mod.json 模组信息描述（无 BOM UTF-8）
已创建备份: unlimited-stacks-mod-1.0.3-limit-2147483647.jar.bak (标注原上限: 2147483647)
已更新名称: unlimited-stacks-mod-1.0.3-limit-1000.jar (标注新上限: 1000)

[SUCCESS] 修改完成！
  - 最终模组文件: unlimited-stacks-mod-1.0.3-limit-1000.jar
  - 备份原始文件: unlimited-stacks-mod-1.0.3-limit-2147483647.jar.bak
```

### 3. 高级用法

- **指定外部 Jar 路径修改**：

  ```powershell
  .\Modify-StackLimit.ps1 -NewLimit 999 -JarPath "C:\mc\mods\unlimited-stacks-mod-1.0.3.jar"
  ```
- **不生成备份文件**：

  ```powershell
  .\Modify-StackLimit.ps1 999 -NoBackup
  ```
- **强制覆盖同名目标文件 / 跳过模组版本校验（谨慎使用）**：

  ```powershell
  .\Modify-StackLimit.ps1 999 -Force
  ```

---

## 🔍 技术原理 (How It Works)

本工具无需源码重新编译，通过严格校验 class 魔数与 JVM 常量池标签后，直接重写 4 字节大端整数完成修补（针对 `unlimited-stacks-mod` `1.0.3` 验证）：

1. **`UnlimitedStacksMod.class` (CP[44])**：
   在 Fabric `DefaultItemComponentEvents.MODIFY` 事件中，为所有非耐久物品设置默认组件 `DataComponents.MAX_STACK_SIZE`。
2. **`ContainerMixin.class` (CP[3])**：
   通过 SpongePowered Mixin 重写 `Container.getMaxStackSize()` 容器容量上限。
3. **`ItemStackMixin.class` (CP[3])**：
   重写 `ItemStack.getMaxStackSize()` 单个物品堆叠上限。
4. **`ExtraCodecsMixin.class` (CP[9])**：
   拦截 `ExtraCodecs.intRange(min, max)`，当 `max == 99`（原版默认数据组件校验上限）时，将合法范围边界扩展为你设定的数值。
5. **`ItemCountDisplayMixin.class`**：
   客户端渲染 Mixin。当数量 `< 1000` 时正常展示全数字；当数量 `≥ 1000` 时自动缩写为 `1.0K`、`1.0M`、`1.0B` 等。

---

## ❓ 常见问题 (FAQ)

#### Q1: 如果游戏里已经有堆叠了 3000 个的物品，此时将上限降低为 1000，多出的物品会消失吗？

**是的，多出的物品会消失！**  
实测证实：在 Minecraft 26.2 中，若现有存档内存在超过新上限的堆叠，直接调低上限并进入游戏后，超出部分会丢失且无法找回。  
⚠️ **请务必注意**：切勿在有大堆叠存档的情况下直接调低上限！请务必先备份存档，在游戏内将大堆叠分摊到多个格子中（确保每格不超过新上限），然后再退出游戏调低模组上限。

#### Q2: 上限数值建议设置多少？

* **上限理论极值**：Java 有符号 32 位整型上限为 `2,147,483,647`。为了防止两个大堆叠相加时发生整数溢出，建议的理论安全极值为 **`1,073,741,823`**（即 `Integer.MAX_VALUE / 2`）。
* **常规推荐数值**：`999`、`1000`、`9999`、`65535`、`1,000,000` 均为日常生存与服务器使用中最推荐的稳定数值。

---

<a name="english-documentation"></a>

## 🌐 English Documentation

### Overview

Minecraft `~26.2` (`26.2.x`, Fabric) natively caps item stack sizes at 99 in its data component codecs. While **[Unlimited Stacks Mod](https://modrinth.com/mod/unlimited-stacks-mod)** (by HarryTheeWizard) lifts this ceiling up to 2.14 billion (`Integer.MAX_VALUE`), it hardcodes the limit in bytecode without providing a config file.

**Unlimited Stacks Customizer** is a zero-dependency PowerShell patcher (verified against mod version `1.0.3`) that validates and modifies the Constant Pool integers directly inside the compiled `.jar`, giving you full control over the exact stack size cap.

> [!WARNING]
> **Warning on Lowering Stack Limits**:
> Actual in-game testing confirms that if an existing world contains item stacks exceeding the new lower limit (e.g., a stack of 3,000 items when lowering the limit to 1,000), **the excess items WILL BE LOST upon entering the game**!  
> **Always back up your world save** and manually split your large stacks across multiple slots before decreasing the stack limit.

### 📥 Prerequisites: Download the Original Mod

> [!NOTE]
> **Distribution Notice**:  
> To respect the original author's copyright, labor, and download metrics, **this repository provides the patcher tool only and does NOT distribute the original mod binary `.jar` file**.

1. Download the original mod from the official Modrinth page:  
   👉 **[Unlimited Stacks Mod on Modrinth (by HarryTheeWizard)](https://modrinth.com/mod/unlimited-stacks-mod)**
2. Place the downloaded `.jar` file (e.g., `unlimited-stacks-mod-1.0.3.jar`) into the same directory as this script (the script automatically searches `$PSScriptRoot`).
3. You can also specify an external file path using the `-JarPath` parameter.

### ✨ Features

- **Customizable Cap**: Set any positive 32-bit integer (`1` ~ `2,147,483,647`), with an overflow warning above `1,073,741,823`.
- **Safe Atomic Patching & Backups**: Validates mod ID/version and all 4 target class constant pools first, writes to a temporary file in the same directory, preserves conflicting historical backups with timestamps, and refuses to silently overwrite an existing target jar unless `-Force` is specified.
- **Clean Renaming**: Labels both the backup (`...-limit-<old>.jar.bak`) and the patched jar (`...-limit-<new>.jar`) with an end-anchored regex so repeated edits stay tidy without mangling unrelated filenames.
- **Zero Build Dependencies**: Pure Windows PowerShell 5.1+ and .NET — no JDK, Gradle, or Fabric Loom required to patch (Java 25 is still required to run Minecraft 26.2).
- **Standards-Compliant Metadata**: Rewrites `fabric.mod.json` using UTF-8 **without BOM** and `InvariantCulture` number formatting.

### Quick Commands

> [!TIP]
> If Windows blocks script execution due to `ExecutionPolicy`, run `Unblock-File .\Modify-StackLimit.ps1` or invoke:
> ```powershell
> powershell -ExecutionPolicy Bypass -File .\Modify-StackLimit.ps1 1000
> ```

```powershell
# View current stack size cap
.\Modify-StackLimit.ps1

# Change stack size cap to 1000
.\Modify-StackLimit.ps1 1000

# Specify custom file and skip backup
.\Modify-StackLimit.ps1 -NewLimit 999 -JarPath "path/to/mod.jar" -NoBackup

# Force overwrite target collision / bypass version check (use with caution)
.\Modify-StackLimit.ps1 999 -Force
```

### 🔍 How It Works

Instead of recompiling from source, the script checks class magic bytes (`0xCAFEBABE`), parses the JVM Constant Pool (including 2-slot `CONSTANT_Long` / `CONSTANT_Double` entries and rejecting unknown tags), and rewrites the 4-byte big-endian `CONSTANT_Integer` values in the 4 hardcoded locations verified for mod `1.0.3`:

1. **`UnlimitedStacksMod.class` (CP[44])**: Sets `DataComponents.MAX_STACK_SIZE` for non-damageable items via `DefaultItemComponentEvents.MODIFY`.
2. **`ContainerMixin.class` (CP[3])**: Overrides `Container.getMaxStackSize()`.
3. **`ItemStackMixin.class` (CP[3])**: Overrides `ItemStack.getMaxStackSize()`.
4. **`ExtraCodecsMixin.class` (CP[9])**: Expands `ExtraCodecs.intRange(min, max)` when `max == 99`.
5. **`ItemCountDisplayMixin.class`**: Client-side renderer that abbreviates item counts `>= 1000` (`K`, `M`, `B`, `T`, `Q`, `Qi`).

### ❓ FAQ

- **Will excess items disappear if I lower the stack limit on an existing world?**  
  **Yes.** In-game testing confirmed that lowering the limit below an existing stack size causes excess items to be lost. Always back up your save and split large stacks first.
- **What stack limit should I choose?**  
  The Java signed 32-bit max is `2,147,483,647`, while the recommended safe ceiling to avoid addition overflow is **`1,073,741,823`** (`Integer.MAX_VALUE / 2`). Common practical values are `999`, `1000`, `9999`, `65535`, or `1,000,000`.

---

## 🤝 致谢与许可协议 (Credits & License)

- **原模组开发 (Original Mod)**：[HarryTheeWizard](https://modrinth.com/user/HarryTheeWizard) - [Unlimited Stacks Mod on Modrinth](https://modrinth.com/mod/unlimited-stacks-mod)（原模组在其 `fabric.mod.json` 中声明采用 MIT License，本仓库不分发原模组 Jar 文件）。
- **本仓库许可协议 (License)**：本仓库采用 **[MIT + NO CLAUDE License (MITNC-1.0)](LICENSE)**（`SPDX-License-Identifier: LicenseRef-MITNC-1.0`）。  
  > *Note: MITNC-1.0 is a source-available license rather than an OSI-approved open-source license.*
