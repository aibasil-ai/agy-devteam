# agy-devteam 靜態結構與 frontmatter 檢查（PS 5.1 與 pwsh 7 皆可執行，無外部依賴）
[CmdletBinding()]
param(
    [string]$RepoRoot
)

$ErrorActionPreference = 'Stop'

if (-not $RepoRoot) {
    $RepoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
}
$RepoRoot = [IO.Path]::GetFullPath($RepoRoot)
$PluginRoot = Join-Path $RepoRoot 'plugins/agy-devteam'

$script:passed = 0
$script:failed = 0

function Invoke-Check([string]$CheckName, [scriptblock]$Test) {
    try {
        & $Test
        $script:passed++
        Write-Host "PASS  $CheckName"
    } catch {
        $script:failed++
        Write-Host "FAIL  ${CheckName}: $($_.Exception.Message.Trim())"
    }
}

function Parse-SimpleFrontmatter([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "找不到檔案：$Path"
    }
    $raw = [IO.File]::ReadAllText($Path, [Text.UTF8Encoding]::new($false))
    $norm = ($raw -replace "`r`n", "`n") -replace "`r", "`n"
    $lines = @($norm -split "`n")
    if ($lines.Count -lt 3 -or $lines[0].Trim() -ne '---') {
        throw '第 1 行不是 frontmatter 開頭「---」'
    }
    $close = -1
    for ($i = 1; $i -lt $lines.Count; $i++) {
        if ($lines[$i].Trim() -eq '---') { $close = $i; break }
    }
    if ($close -lt 1) {
        throw '找不到 frontmatter 結尾「---」'
    }

    $fmLines = @()
    if ($close -gt 1) { $fmLines = @($lines[1..($close - 1)]) }
    $bodyLines = @()
    if ($close + 1 -lt $lines.Count) { $bodyLines = @($lines[($close + 1)..($lines.Count - 1)]) }
    $body = $bodyLines -join "`n"

    $topKeys = @{}
    $scalars = @{}
    $tools = New-Object System.Collections.Generic.List[string]
    $currentKey = $null
    $topKeyPattern = '^([A-Za-z][A-Za-z0-9_-]*)\s*:(.*)$'

    for ($i = 0; $i -lt $fmLines.Count; $i++) {
        $line = $fmLines[$i]
        $lineNo = $i + 2
        if ($line -match $topKeyPattern) {
            $k = $Matches[1]
            $rest = $Matches[2].Trim()
            if (-not $topKeys.ContainsKey($k)) { $topKeys[$k] = $lineNo }
            $currentKey = $k
            if ($k -eq 'tools' -and $rest -match '^\[(.*)\]$') {
                foreach ($item in ($Matches[1] -split ',')) {
                    $t = $item.Trim().Trim('"').Trim("'")
                    if ($t) { $tools.Add($t) }
                }
            } elseif ($rest -and $rest -ne '>-' -and $rest -ne '|') {
                $scalars[$k] = $rest.Trim('"').Trim("'")
            }
            continue
        }
        if ($currentKey -eq 'tools' -and $line -match '^\s*-\s*(.+?)\s*$') {
            $t = $Matches[1].Trim().Trim('"').Trim("'")
            if ($t) { $tools.Add($t) }
        }
    }

    @{
        TopKeys = $topKeys
        Scalars = $scalars
        Tools   = @($tools)
        Body    = $body
    }
}

Write-Host "agy-devteam 靜態驗證"
Write-Host "專案根目錄：$RepoRoot"
Write-Host ''

# 1. .agents/plugins.json
Invoke-Check '.agents/plugins.json 合法且指向 plugins' {
    $p = Join-Path $RepoRoot '.agents/plugins.json'
    if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { throw '找不到 .agents/plugins.json' }
    $obj = [IO.File]::ReadAllText($p, [Text.UTF8Encoding]::new($false)) | ConvertFrom-Json
    if (-not $obj.entries) { throw '缺少 entries 欄位' }
    $hits = @($obj.entries | Where-Object { $_.path -ceq 'plugins' })
    if ($hits.Count -eq 0) { throw 'entries 中找不到 path="plugins"' }
}

# 2. plugin.json
Invoke-Check 'plugin.json 欄位與格式檢查' {
    $p = Join-Path $PluginRoot 'plugin.json'
    if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { throw '找不到 plugin.json' }
    $obj = [IO.File]::ReadAllText($p, [Text.UTF8Encoding]::new($false)) | ConvertFrom-Json
    $allowed = @('name', 'displayName', 'version', 'description', 'logo', 'suggestedPrompts', 'author', 'homepage', 'repository', 'disabled')
    $required = @('name', 'displayName', 'version', 'description', 'logo', 'suggestedPrompts')
    $props = @($obj.PSObject.Properties | ForEach-Object { $_.Name })
    foreach ($req in $required) {
        if ($props -notcontains $req) { throw "缺少必要欄位：$req" }
    }
    foreach ($prop in $props) {
        if ($allowed -notcontains $prop) { throw "包含未支援的頂層欄位：$prop" }
    }
    if ($obj.name -cne 'agy-devteam') { throw "name 必須為 agy-devteam，實際為 $($obj.name)" }
    $logoPath = Join-Path $PluginRoot ($obj.logo -replace '/', [IO.Path]::DirectorySeparatorChar)
    if (-not (Test-Path -LiteralPath $logoPath -PathType Leaf)) { throw "找不到 logo 檔案：$($obj.logo)" }
    $prompts = @($obj.suggestedPrompts)
    if ($prompts.Count -lt 1 -or $prompts.Count -gt 3) { throw "suggestedPrompts 數量應為 1..3，實際為 $($prompts.Count)" }
    foreach ($sp in $prompts) {
        if ([string]::IsNullOrWhiteSpace($sp)) { throw 'suggestedPrompts 不可包含空字串' }
    }
}

# 3. rules/AGENTS.md
Invoke-Check 'rules/AGENTS.md 無 frontmatter 且低於 24KB' {
    $p = Join-Path $PluginRoot 'rules/AGENTS.md'
    if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { throw '找不到 rules/AGENTS.md' }
    $bytes = [IO.File]::ReadAllBytes($p)
    if ($bytes.Length -ge 24000) { throw "檔案過大（$($bytes.Length) bytes >= 24000）" }
    $text = [Text.UTF8Encoding]::new($false).GetString($bytes)
    if ($text.TrimStart() -match '^---') { throw 'rules/AGENTS.md 不應包含 YAML frontmatter' }
}

# 4. skills/devteam/SKILL.md
Invoke-Check 'skills/devteam/SKILL.md frontmatter 與內容檢查' {
    $p = Join-Path $PluginRoot 'skills/devteam/SKILL.md'
    $info = Parse-SimpleFrontmatter $p
    if (-not $info.TopKeys.ContainsKey('name') -or $info.Scalars['name'] -cne 'devteam') {
        throw 'SKILL.md 的 name 必須為 devteam'
    }
    if (-not $info.TopKeys.ContainsKey('description')) {
        throw 'SKILL.md 缺少 description'
    }
    if ($info.Body -notmatch 'invoke_subagent') {
        throw 'SKILL.md 應說明使用 invoke_subagent 派工'
    }
}

# 5. 10 agent files
$expectedRoles = @(
    'devteam-lead',
    'devteam-planner',
    'devteam-researcher',
    'devteam-implementer',
    'devteam-tester',
    'devteam-reviewer',
    'devteam-debugger',
    'devteam-docs-writer',
    'devteam-release',
    'devteam-security'
)
$requiredKeys = @('name', 'description', 'mainAgent', 'subagent', 'tools')
$forbiddenKeys = @('mode', 'color', 'permissions', 'permission', 'model', 'temperature', 'top_p', 'prompt', 'disable', 'maxSteps')
$validTools = @(
    'read_file', 'edit_file', 'write_file', 'run_command', 'manage_task',
    'search_web', 'invoke_subagent', 'send_message', 'manage_subagents',
    'define_subagent', 'ask_question', 'update_focus', 'update_steps'
)
$readOnlyRoles = @('devteam-researcher', 'devteam-reviewer', 'devteam-security')
$noShellRoles = @('devteam-planner', 'devteam-docs-writer')

$agentsDir = Join-Path $PluginRoot 'agents'
$actualAgentFiles = @()
if (Test-Path -LiteralPath $agentsDir -PathType Container) {
    $actualAgentFiles = @(Get-ChildItem -LiteralPath $agentsDir -Filter '*.md' -File | ForEach-Object { $_.BaseName } | Sort-Object)
}

Invoke-Check 'agents 目錄剛好包含預期的 10 個角色檔' {
    $expectedSorted = @($expectedRoles | Sort-Object)
    $missing = @($expectedSorted | Where-Object { $actualAgentFiles -notcontains $_ })
    $extra = @($actualAgentFiles | Where-Object { $expectedSorted -notcontains $_ })
    if ($missing.Count -gt 0) { throw ('缺少角色檔：' + ($missing -join ', ')) }
    if ($extra.Count -gt 0) { throw ('多出角色檔：' + ($extra -join ', ')) }
}

foreach ($role in $expectedRoles) {
    Invoke-Check "角色結構與權限檢查 $role.md" {
        $path = Join-Path $agentsDir "$role.md"
        $info = Parse-SimpleFrontmatter $path
        $haveKeys = @($info.TopKeys.Keys)

        $missing = @($requiredKeys | Where-Object { $haveKeys -notcontains $_ })
        if ($missing.Count -gt 0) { throw ('缺少欄位：' + ($missing -join ', ')) }

        $bad = @($forbiddenKeys | Where-Object { $haveKeys -contains $_ })
        if ($bad.Count -gt 0) { throw ('包含禁用/舊版欄位：' + ($bad -join ', ')) }

        if ($info.Scalars['name'] -cne $role) {
            throw "frontmatter name ($($info.Scalars['name'])) 與檔名 ($role) 不符"
        }

        if ($info.Tools.Count -eq 0) { throw 'tools 清單不可為空' }
        foreach ($t in $info.Tools) {
            if ($validTools -notcontains $t) { throw "未知工具名稱：$t" }
        }

        if ($role -ceq 'devteam-lead') {
            if ($info.Scalars['mainAgent'] -cne 'true' -or $info.Scalars['subagent'] -cne 'false') {
                throw 'devteam-lead 必須設定 mainAgent: true 與 subagent: false'
            }
            if ($info.Tools -notcontains 'invoke_subagent') {
                throw 'devteam-lead 必須包含 invoke_subagent'
            }
        } else {
            if ($info.Scalars['mainAgent'] -cne 'true' -or $info.Scalars['subagent'] -cne 'true') {
                throw "$role 必須設定 mainAgent: true 與 subagent: true"
            }
            foreach ($subTool in @('invoke_subagent', 'send_message', 'manage_subagents', 'define_subagent')) {
                if ($info.Tools -contains $subTool) {
                    throw "$role 不可擁有派工工具 $subTool"
                }
            }
        }

        if ($readOnlyRoles -contains $role) {
            foreach ($wTool in @('edit_file', 'write_file', 'run_command', 'manage_task')) {
                if ($info.Tools -contains $wTool) {
                    throw "唯讀角色 $role 不可擁有 $wTool"
                }
            }
        }

        if ($noShellRoles -contains $role) {
            foreach ($sTool in @('run_command', 'manage_task')) {
                if ($info.Tools -contains $sTool) {
                    throw "無 shell 角色 $role 不可擁有 $sTool"
                }
            }
        }

        if ($info.Body -notmatch 'AGENTS\.md') {
            throw 'system prompt 未要求讀取專案 AGENTS.md'
        }
        if ($info.Body -notmatch 'Always reply in the same language the user used') {
            throw 'system prompt 未包含跟隨使用者語言回覆約定'
        }
    }
}

# 6. scripts/install.sh LF & Bash 3.2 compatibility
Invoke-Check 'scripts/install.sh 為純 LF 換行且不含 declare -A' {
    $shPath = Join-Path $RepoRoot 'scripts/install.sh'
    if (-not (Test-Path -LiteralPath $shPath -PathType Leaf)) { throw '找不到 scripts/install.sh' }
    $text = [IO.File]::ReadAllText($shPath, [Text.UTF8Encoding]::new($false))
    if ($text.Contains("`r")) { throw 'install.sh 包含 CR (\r)，請轉為 LF (\n)' }
    if ($text -match 'declare\s+-A') { throw 'install.sh 使用了 declare -A（不相容 macOS Bash 3.2）' }
}

Write-Host ''
Write-Host "總計：$passed 項通過，$failed 項失敗"
if ($failed -gt 0) { exit 1 }
exit 0
