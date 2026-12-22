[CmdletBinding()]
param (
    [Parameter(Position = 0)]
    [int]$NewLimit,

    [Parameter(Position = 1)]
    [string]$JarPath = "",

    [switch]$NoBackup,

    [switch]$Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$originalOutputEncoding = [Console]::OutputEncoding
try {
    [Console]::OutputEncoding = [System.Text.Encoding]::UTF8

    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem

    $SupportedModId = "unlimited_stacks_mod"
    $SupportedModVersion = "1.0.3"
    $RecommendedSafeMax = 1073741823 # Integer.MAX_VALUE / 2
    $InvariantCulture = [System.Globalization.CultureInfo]::InvariantCulture
    $Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

    $targets = [ordered]@{
        "com/harrytheewizard/unlimitedstacks/UnlimitedStacksMod.class" = 44
        "com/harrytheewizard/unlimitedstacks/mixin/ContainerMixin.class" = 3
        "com/harrytheewizard/unlimitedstacks/mixin/ItemStackMixin.class" = 3
        "com/harrytheewizard/unlimitedstacks/mixin/ExtraCodecsMixin.class" = 9
    }

    function Read-ExactBytes([System.IO.BinaryReader]$reader, [int]$count) {
        $data = $reader.ReadBytes($count)
        if ($data.Length -ne $count) {
            throw "class 文件已截断（期望读取 $count 字节，实际仅读取 $($data.Length) 字节）。"
        }
        return $data
    }

    function Read-U1([System.IO.BinaryReader]$reader) {
        return [int]$reader.ReadByte()
    }

    function Read-U2([System.IO.BinaryReader]$reader) {
        $b = Read-ExactBytes $reader 2
        return (([int]$b[0] -shl 8) -bor [int]$b[1])
    }

    function Read-S4([System.IO.BinaryReader]$reader) {
        $b = Read-ExactBytes $reader 4
        return (([int]$b[0] -shl 24) -bor ([int]$b[1] -shl 16) -bor ([int]$b[2] -shl 8) -bor [int]$b[3])
    }

    function Get-CPIntegerOffset([byte[]]$bytes, [int]$cpIndex) {
        $stream = New-Object System.IO.MemoryStream(,$bytes)
        $reader = New-Object System.IO.BinaryReader($stream)
        try {
            $magic = Read-ExactBytes $reader 4
            if ($magic[0] -ne 0xCA -or $magic[1] -ne 0xFE -or $magic[2] -ne 0xBA -or $magic[3] -ne 0xBE) {
                throw "不是有效的 Java class 文件（魔数不是 0xCAFEBABE）。"
            }

            $null = Read-U2 $reader # minor_version
            $null = Read-U2 $reader # major_version
            $cpCount = Read-U2 $reader

            if ($cpIndex -lt 1 -or $cpIndex -ge $cpCount) {
                throw "常量池索引 CP[$cpIndex] 超出范围 (1..$($cpCount - 1))。"
            }

            $i = 1
            while ($i -lt $cpCount) {
                $tag = Read-U1 $reader
                if ($i -eq $cpIndex) {
                    if ($tag -ne 3) {
                        throw "CP[$cpIndex] 不是 CONSTANT_Integer 标签 (实际 Tag: $tag)。"
                    }
                    $offset = [int]$stream.Position
                    $val = Read-S4 $reader
                    return @{ Offset = $offset; Value = $val }
                }

                switch ($tag) {
                    1  { $len = Read-U2 $reader; $null = Read-ExactBytes $reader $len } # CONSTANT_Utf8
                    3  { $null = Read-ExactBytes $reader 4 }                            # CONSTANT_Integer
                    4  { $null = Read-ExactBytes $reader 4 }                            # CONSTANT_Float
                    5  { $null = Read-ExactBytes $reader 8; $i++ }                      # CONSTANT_Long (2 slots)
                    6  { $null = Read-ExactBytes $reader 8; $i++ }                      # CONSTANT_Double (2 slots)
                    7  { $null = Read-ExactBytes $reader 2 }                            # CONSTANT_Class
                    8  { $null = Read-ExactBytes $reader 2 }                            # CONSTANT_String
                    9  { $null = Read-ExactBytes $reader 4 }                            # CONSTANT_Fieldref
                    10 { $null = Read-ExactBytes $reader 4 }                            # CONSTANT_Methodref
                    11 { $null = Read-ExactBytes $reader 4 }                            # CONSTANT_InterfaceMethodref
                    12 { $null = Read-ExactBytes $reader 4 }                            # CONSTANT_NameAndType
                    15 { $null = Read-ExactBytes $reader 3 }                            # CONSTANT_MethodHandle
                    16 { $null = Read-ExactBytes $reader 2 }                            # CONSTANT_MethodType
                    17 { $null = Read-ExactBytes $reader 4 }                            # CONSTANT_Dynamic
                    18 { $null = Read-ExactBytes $reader 4 }                            # CONSTANT_InvokeDynamic
                    19 { $null = Read-ExactBytes $reader 2 }                            # CONSTANT_Module
                    20 { $null = Read-ExactBytes $reader 2 }                            # CONSTANT_Package
                    default {
                        throw "遇到未知的常量池标签: $tag (CP[$i])。"
                    }
                }
                $i++
            }
            throw "未找到常量池条目 CP[$cpIndex]。"
        } finally {
            $reader.Dispose()
            $stream.Dispose()
        }
    }

    function Read-ZipEntryBytes([System.IO.Compression.ZipArchiveEntry]$entry) {
        $src = $entry.Open()
        $mem = New-Object System.IO.MemoryStream
        try {
            $src.CopyTo($mem)
            return $mem.ToArray()
        } finally {
            $mem.Dispose()
            $src.Dispose()
        }
    }

    function Write-ZipEntryBytes([System.IO.Compression.ZipArchive]$zip, [string]$entryName, [byte[]]$bytes) {
        $existing = $zip.GetEntry($entryName)
        if ($existing) {
            $existing.Delete()
        }
        $newEntry = $zip.CreateEntry($entryName, [System.IO.Compression.CompressionLevel]::Optimal)
        $dst = $newEntry.Open()
        try {
            $dst.Write($bytes, 0, $bytes.Length)
        } finally {
            $dst.Dispose()
        }
    }

    function Read-FabricModMetadata([System.IO.Compression.ZipArchive]$zip) {
        $entry = $zip.GetEntry("fabric.mod.json")
        if (-not $entry) {
            return $null
        }
        $rawBytes = Read-ZipEntryBytes $entry
        $jsonText = $Utf8NoBom.GetString($rawBytes)
        # 兼容极少数带 BOM 的文件进行解析
        if ($jsonText.Length -gt 0 -and $jsonText[0] -eq [char]0xFEFF) {
            $jsonText = $jsonText.Substring(1)
        }
        return @{
            Text = $jsonText
            Meta = ($jsonText | ConvertFrom-Json)
        }
    }

    function Get-CleanBaseName([string]$jarPath) {
        $fileName = [System.IO.Path]::GetFileName($jarPath)
        $baseName = [System.IO.Path]::GetFileNameWithoutExtension($fileName)
        return ($baseName -replace '(?i)(?:[-_.]limit[-_.](?:\d+|mixed))+$', '')
    }

    function Resolve-BackupPath([string]$dir, [string]$cleanBase, [string]$oldLimitLabel, [string]$sourceJarPath) {
        $candidate = Join-Path $dir "$cleanBase-limit-$oldLimitLabel.jar.bak"
        if (-not (Test-Path -LiteralPath $candidate -PathType Leaf)) {
            return @{ Path = $candidate; AlreadyMatches = $false }
        }

        $srcHash = (Get-FileHash -LiteralPath $sourceJarPath -Algorithm SHA256).Hash
        $bakHash = (Get-FileHash -LiteralPath $candidate -Algorithm SHA256).Hash
        if ($srcHash -eq $bakHash) {
            return @{ Path = $candidate; AlreadyMatches = $true }
        }

        $timestamp = Get-Date -Format "yyyyMMddHHmmss"
        $fallback = Join-Path $dir "$cleanBase-limit-$oldLimitLabel-$timestamp.jar.bak"
        if (Test-Path -LiteralPath $fallback -PathType Leaf) {
            $suffix = [guid]::NewGuid().ToString("N").Substring(0, 8)
            $fallback = Join-Path $dir "$cleanBase-limit-$oldLimitLabel-$timestamp-$suffix.jar.bak"
        }
        return @{ Path = $fallback; AlreadyMatches = $false }
    }

    # 验证参数：区分“未传入 NewLimit（查看模式）”与“显式传入非法值”
    $hasNewLimit = $PSBoundParameters.ContainsKey("NewLimit")
    if ($hasNewLimit -and $NewLimit -le 0) {
        throw "NewLimit 必须为正整数（范围: 1 ~ $([int]::MaxValue.ToString('N0', $InvariantCulture))），当前传入: $NewLimit。"
    }

    # 自动解析 Jar 路径（优先使用脚本所在目录 $PSScriptRoot）
    $scriptDir = if (-not [string]::IsNullOrWhiteSpace($PSScriptRoot)) { $PSScriptRoot } else { (Get-Location).Path }
    if ([string]::IsNullOrWhiteSpace($JarPath)) {
        $defaultJar = Join-Path $scriptDir "unlimited-stacks-mod-1.0.3.jar"
        if (Test-Path -LiteralPath $defaultJar -PathType Leaf) {
            $JarPath = $defaultJar
        } else {
            $found = @(Get-ChildItem -LiteralPath $scriptDir -File -Filter "unlimited-stacks-mod*.jar" |
                Where-Object { $_.Extension -ieq ".jar" })
            if ($found.Count -eq 1) {
                $JarPath = $found[0].FullName
            } elseif ($found.Count -gt 1) {
                Write-Warning "在 $scriptDir 中发现多个 mod jar 文件，请使用 -JarPath 参数明确指定要操作的文件："
                $found | ForEach-Object { Write-Host "  - $($_.Name)" }
                exit 1
            } else {
                throw "在脚本目录 ($scriptDir) 下未找到 unlimited-stacks-mod*.jar 文件！请先下载原版模组放到同级目录，或使用 -JarPath 指定路径。"
            }
        }
    }

    if (-not (Test-Path -LiteralPath $JarPath -PathType Leaf)) {
        throw "找不到目标文件: $JarPath"
    }
    $resolvedJar = Resolve-Path -LiteralPath $JarPath
    $jarFullPath = $resolvedJar.ProviderPath

    # 模式 1: 仅查看当前数值（允许显式查看 .jar.bak 备份文件）
    if (-not $hasNewLimit) {
        Write-Host "`n=== Unlimited Stacks Mod: 读取当前设置 ===" -ForegroundColor Cyan
        Write-Host "模组文件: $(Split-Path -Leaf $jarFullPath)"
        $zip = [System.IO.Compression.ZipFile]::OpenRead($jarFullPath)
        try {
            $metaInfo = Read-FabricModMetadata $zip
            if ($metaInfo) {
                Write-Host "模组信息: $($metaInfo.Meta.id) v$($metaInfo.Meta.version)"
                if ($metaInfo.Meta.id -ne $SupportedModId) {
                    Write-Warning "模组 ID 与预期 ($SupportedModId) 不符，以下常量池读取结果可能不准确。"
                } elseif ($metaInfo.Meta.version -ne $SupportedModVersion) {
                    Write-Warning "当前脚本仅验证过模组版本 $SupportedModVersion，检测到版本为 $($metaInfo.Meta.version)，常量池索引可能已变化。"
                }
            } else {
                Write-Warning "未找到 fabric.mod.json。"
            }

            foreach ($kv in $targets.GetEnumerator()) {
                $entry = $zip.GetEntry($kv.Key)
                if (-not $entry) {
                    Write-Warning "缺少类: $($kv.Key)"
                    continue
                }
                $bytes = Read-ZipEntryBytes $entry
                $info = Get-CPIntegerOffset $bytes $kv.Value
                Write-Host ("  [{0}] -> {1} (0x{2:X8})" -f ([System.IO.Path]::GetFileName($kv.Key)), $info.Value.ToString("N0", $InvariantCulture), $info.Value) -ForegroundColor Green
            }
        } finally {
            $zip.Dispose()
        }
        Write-Host "`n使用说明: 若要修改上限，请指定正整数参数，例如: .\Modify-StackLimit.ps1 1000" -ForegroundColor Yellow
        exit 0
    }

    # 模式 2: 修改上限数值
    if ([System.IO.Path]::GetExtension($jarFullPath) -ine ".jar") {
        throw "修改模式仅支持 .jar 文件，当前文件为: $(Split-Path -Leaf $jarFullPath)"
    }

    if ($NewLimit -gt $RecommendedSafeMax) {
        Write-Warning "新上限 $($NewLimit.ToString('N0', $InvariantCulture)) 超过了推荐的安全极值 $($RecommendedSafeMax.ToString('N0', $InvariantCulture))，在部分相加/合并操作中可能存在 32 位整数溢出风险。"
    }

    Write-Host "`n=== Unlimited Stacks Mod: 开始修改堆叠上限 ===" -ForegroundColor Cyan
    Write-Host "当前文件: $(Split-Path -Leaf $jarFullPath)"
    Write-Host "新上限值: $($NewLimit.ToString('N0', $InvariantCulture)) (0x$($NewLimit.ToString('X8')))"

    # 1. 单次只读扫描：校验模组元数据与全部 4 个目标类常量池
    $patchedClasses = [ordered]@{}
    $oldValues = @()
    $originalJsonText = $null

    $zipRead = [System.IO.Compression.ZipFile]::OpenRead($jarFullPath)
    try {
        $metaInfo = Read-FabricModMetadata $zipRead
        if (-not $metaInfo) {
            throw "未在 jar 中找到 fabric.mod.json，请确认这是有效的 Fabric 模组。"
        }
        if ($metaInfo.Meta.id -ne $SupportedModId) {
            throw "目标 jar 的模组 ID 为 '$($metaInfo.Meta.id)'，并非 '$SupportedModId'，已中止操作。"
        }
        if ($metaInfo.Meta.version -ne $SupportedModVersion) {
            if (-not $Force) {
                throw "当前脚本仅验证过模组版本 $SupportedModVersion（检测到 $($metaInfo.Meta.version)）。常量池索引可能已变化，已中止操作。如确认兼容，可附加 -Force 参数继续。"
            }
            Write-Warning "检测到未验证的模组版本 $($metaInfo.Meta.version)，已因 -Force 继续执行。"
        }
        $originalJsonText = $metaInfo.Text

        $newBytes = [System.BitConverter]::GetBytes([int]$NewLimit)
        if ([System.BitConverter]::IsLittleEndian) {
            [Array]::Reverse($newBytes)
        }

        foreach ($kv in $targets.GetEnumerator()) {
            $entry = $zipRead.GetEntry($kv.Key)
            if (-not $entry) {
                throw "未在 jar 中找到关键类: $($kv.Key)"
            }
            $classBytes = Read-ZipEntryBytes $entry
            $info = Get-CPIntegerOffset $classBytes $kv.Value
            $oldValues += $info.Value

            [System.Array]::Copy($newBytes, 0, $classBytes, $info.Offset, 4)
            $patchedClasses[$kv.Key] = @{
                Bytes    = $classBytes
                OldValue = $info.Value
            }
        }
    } finally {
        $zipRead.Dispose()
    }

    $uniqueOldValues = @($oldValues | Select-Object -Unique)
    if ($uniqueOldValues.Count -gt 1) {
        Write-Warning "检测到 4 个目标类的当前上限值不一致: $($oldValues -join ', ')。本次修改将全部统一为 $($NewLimit.ToString('N0', $InvariantCulture))。"
        $oldLimitLabel = "mixed"
    } else {
        $oldLimitLabel = [string]$uniqueOldValues[0]
        if ($uniqueOldValues[0] -eq $NewLimit -and -not $Force) {
            Write-Host "`n[INFO] 当前模组堆叠上限已经是 $($NewLimit.ToString('N0', $InvariantCulture))，无需修改（如仍需重打包请附加 -Force）。" -ForegroundColor Yellow
            exit 0
        }
    }

    # 2. 计算备份与目标文件路径，并防止静默覆盖已有文件
    $dir = Split-Path -Parent $jarFullPath
    $cleanBase = Get-CleanBaseName $jarFullPath
    $newJarFileName = "$cleanBase-limit-$NewLimit.jar"
    $newJarFullPath = Join-Path $dir $newJarFileName
    $isRenaming = -not [string]::Equals($newJarFullPath, $jarFullPath, [System.StringComparison]::OrdinalIgnoreCase)

    if ($isRenaming -and (Test-Path -LiteralPath $newJarFullPath -PathType Leaf) -and -not $Force) {
        throw "目标文件 '$newJarFileName' 已存在。为防止误删已有文件，已中止操作。请先移走该文件，或附加 -Force 参数覆盖。"
    }

    # 3. 写入同目录临时文件，全部成功后才替换目标文件
    $tempJarPath = Join-Path $dir (".{0}.{1}.tmp" -f $cleanBase, [guid]::NewGuid().ToString("N"))
    $backupResult = $null

    try {
        Copy-Item -LiteralPath $jarFullPath -Destination $tempJarPath -Force

        $zipUpdate = [System.IO.Compression.ZipFile]::Open($tempJarPath, [System.IO.Compression.ZipArchiveMode]::Update)
        try {
            foreach ($kv in $patchedClasses.GetEnumerator()) {
                Write-ZipEntryBytes $zipUpdate $kv.Key $kv.Value.Bytes
                Write-Host ("  [已修改] {0}: {1} -> {2}" -f ([System.IO.Path]::GetFileName($kv.Key)), $kv.Value.OldValue.ToString("N0", $InvariantCulture), $NewLimit.ToString("N0", $InvariantCulture)) -ForegroundColor Green
            }

            $newDesc = "Raises the item and container max stack size cap to $($NewLimit.ToString('N0', $InvariantCulture))."
            $descPattern = '("description"\s*:\s*")((?:\\.|[^"\\])*)(")'
            if ([regex]::IsMatch($originalJsonText, $descPattern)) {
                $updatedJson = [regex]::Replace($originalJsonText, $descPattern, {
                    param($m)
                    return $m.Groups[1].Value + $newDesc + $m.Groups[3].Value
                })
                $updatedJsonBytes = $Utf8NoBom.GetBytes($updatedJson)
                Write-ZipEntryBytes $zipUpdate "fabric.mod.json" $updatedJsonBytes
                Write-Host "  [已更新] fabric.mod.json 模组信息描述（无 BOM UTF-8）" -ForegroundColor Green
            } else {
                Write-Warning "未在 fabric.mod.json 中匹配到 description 字段，已保留原内容。"
            }
        } finally {
            $zipUpdate.Dispose()
        }

        # 4. 备份原文件（不会静默覆盖内容不同的历史备份）
        if (-not $NoBackup) {
            $backupResult = Resolve-BackupPath $dir $cleanBase $oldLimitLabel $jarFullPath
            $backupFileName = Split-Path -Leaf $backupResult.Path
            if ($backupResult.AlreadyMatches) {
                Write-Host "备份已存在且内容一致，跳过覆盖: $backupFileName" -ForegroundColor DarkGray
            } else {
                Copy-Item -LiteralPath $jarFullPath -Destination $backupResult.Path
                Write-Host "已创建备份: $backupFileName (标注原上限: $oldLimitLabel)" -ForegroundColor DarkGray
            }
        }

        # 5. 原子落盘替换 / 重命名
        if ($isRenaming) {
            if (Test-Path -LiteralPath $newJarFullPath -PathType Leaf) {
                [System.IO.File]::Replace($tempJarPath, $newJarFullPath, $null)
            } else {
                [System.IO.File]::Move($tempJarPath, $newJarFullPath)
            }
            Remove-Item -LiteralPath $jarFullPath -Force
            Write-Host "已更新名称: $newJarFileName (标注新上限: $NewLimit)" -ForegroundColor Green
        } else {
            [System.IO.File]::Replace($tempJarPath, $jarFullPath, $null)
        }
    } finally {
        if (Test-Path -LiteralPath $tempJarPath -PathType Leaf) {
            Remove-Item -LiteralPath $tempJarPath -Force -ErrorAction SilentlyContinue
        }
    }

    Write-Host "`n[SUCCESS] 修改完成！" -ForegroundColor Cyan
    Write-Host "  - 最终模组文件: $newJarFileName" -ForegroundColor Cyan
    if (-not $NoBackup -and $backupResult) {
        Write-Host "  - 备份原始文件: $(Split-Path -Leaf $backupResult.Path)" -ForegroundColor DarkGray
    }
    exit 0
} catch {
    Write-Error $_.Exception.Message
    exit 1
} finally {
    [Console]::OutputEncoding = $originalOutputEncoding
}
