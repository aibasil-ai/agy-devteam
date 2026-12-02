# agy-devteam 安裝器回歸測試（於 $env:TEMP 隔離執行，不碰真實使用者設定）
[CmdletBinding()]
param(
    [string]$InstallerPath
)

$ErrorActionPreference = 'Stop'

if (-not $InstallerPath) {
    $repoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $InstallerPath = Join-Path $repoRoot 'scripts/install.ps1'
}
$InstallerPath = [IO.Path]::GetFullPath($InstallerPath)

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

function Invoke-Installer([string[]]$Arguments) {
    $exe = (Get-Process -Id $PID).Path
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $exe
    $quotedArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $InstallerPath + '"'))
    foreach ($a in $Arguments) {
        if ($a -match '\s') { $quotedArgs += ('"' + $a + '"') }
        else { $quotedArgs += $a }
    }
    $psi.Arguments = $quotedArgs -join ' '
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.RedirectStandardInput = $true
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true

    $proc = [System.Diagnostics.Process]::Start($psi)
    $proc.StandardInput.Close()
    $stdout = $proc.StandardOutput.ReadToEnd()
    $stderr = $proc.StandardError.ReadToEnd()
    $proc.WaitForExit()

    @{
        ExitCode = $proc.ExitCode
        Output   = ($stdout + "`n" + $stderr).Trim()
    }
}

$tempBase = Join-Path ([IO.Path]::GetTempPath()) ('agy-devteam-reg-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$projFull = Join-Path $tempBase 'proj-full'
$projPartial = Join-Path $tempBase 'proj-partial'

Write-Host 'agy-devteam 安裝器回歸測試'
Write-Host "暫存目錄：$tempBase"
Write-Host ''

try {
    [IO.Directory]::CreateDirectory($projFull) | Out-Null
    [IO.Directory]::CreateDirectory($projPartial) | Out-Null

    $pluginFull = Join-Path $projFull '.agents/plugins/agy-devteam'
    $pluginPartial = Join-Path $projPartial '.agents/plugins/agy-devteam'

    # Test 1: Fresh full install
    Invoke-Check 'Test 1：全新專案安裝全部 10 個角色與核心檔案' {
        $res = Invoke-Installer @('-Project', $projFull)
        if ($res.ExitCode -ne 0) { throw "安裝失敗 (exit=$($res.ExitCode))：$($res.Output)" }
        foreach ($rel in @('plugin.json', 'README.md', 'assets/logo.svg', 'rules/AGENTS.md', 'skills/devteam/SKILL.md', '.agy-devteam-manifest.sha256')) {
            $p = Join-Path $pluginFull ($rel -replace '/', [IO.Path]::DirectorySeparatorChar)
            if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { throw "缺少安裝檔案：$rel" }
        }
        $agents = @(Get-ChildItem -LiteralPath (Join-Path $pluginFull 'agents') -Filter 'devteam-*.md' -File)
        if ($agents.Count -ne 10) { throw "預期 10 個角色檔，實際 $($agents.Count)" }
    }

    # Test 2: Idempotent re-run
    Invoke-Check 'Test 2：重複安裝具冪等性（全部略過且 exit 0）' {
        $res = Invoke-Installer @('-Project', $projFull)
        if ($res.ExitCode -ne 0) { throw "重複安裝失敗 (exit=$($res.ExitCode))：$($res.Output)" }
        if ($res.Output -notmatch 'already installed, skipped') {
            throw "預期輸出包含 already installed, skipped，實際：$($res.Output)"
        }
    }

    # Test 3: Partial install
    Invoke-Check 'Test 3：指定 -Roles lead,reviewer,devteam-tester 僅安裝 3 個角色' {
        $res = Invoke-Installer @('-Project', $projPartial, '-Roles', 'lead,reviewer,devteam-tester')
        if ($res.ExitCode -ne 0) { throw "部分安裝失敗 (exit=$($res.ExitCode))：$($res.Output)" }
        $agents = @(Get-ChildItem -LiteralPath (Join-Path $pluginPartial 'agents') -Filter 'devteam-*.md' -File | ForEach-Object { $_.BaseName } | Sort-Object)
        $expected = @('devteam-lead', 'devteam-reviewer', 'devteam-tester')
        if (($agents -join ',') -cne ($expected -join ',')) {
            throw "預期 [$($expected -join ',')]，實際 [$($agents -join ',')]"
        }
    }

    # Test 4: Incremental install
    Invoke-Check 'Test 4：增量補裝 -Roles planner 保留原有 3 個角色並新增 planner' {
        $res = Invoke-Installer @('-Project', $projPartial, '-Roles', 'planner')
        if ($res.ExitCode -ne 0) { throw "增量安裝失敗 (exit=$($res.ExitCode))：$($res.Output)" }
        $agents = @(Get-ChildItem -LiteralPath (Join-Path $pluginPartial 'agents') -Filter 'devteam-*.md' -File | ForEach-Object { $_.BaseName } | Sort-Object)
        $expected = @('devteam-lead', 'devteam-planner', 'devteam-reviewer', 'devteam-tester')
        if (($agents -join ',') -cne ($expected -join ',')) {
            throw "預期 [$($expected -join ',')]，實際 [$($agents -join ',')]"
        }
    }

    # Test 5: Partial uninstall
    Invoke-Check 'Test 5：部分解除安裝 -Uninstall -Roles reviewer 僅移除 reviewer' {
        $res = Invoke-Installer @('-Project', $projPartial, '-Uninstall', '-Roles', 'reviewer')
        if ($res.ExitCode -ne 0) { throw "部分移除失敗 (exit=$($res.ExitCode))：$($res.Output)" }
        $agents = @(Get-ChildItem -LiteralPath (Join-Path $pluginPartial 'agents') -Filter 'devteam-*.md' -File | ForEach-Object { $_.BaseName } | Sort-Object)
        $expected = @('devteam-lead', 'devteam-planner', 'devteam-tester')
        if (($agents -join ',') -cne ($expected -join ',')) {
            throw "預期 [$($expected -join ',')]，實際 [$($agents -join ',')]"
        }
        if (-not (Test-Path -LiteralPath (Join-Path $pluginPartial 'plugin.json') -PathType Leaf)) {
            throw '部分移除角色不應刪除 plugin.json'
        }
    }

    # Test 6: Modified file preservation on non-interactive uninstall
    Invoke-Check 'Test 6：非互動移除時保留已修改的 devteam-planner.md 並移除未修改檔案' {
        $plannerPath = Join-Path $pluginPartial 'agents/devteam-planner.md'
        [IO.File]::AppendAllText($plannerPath, "`n# user customization`n", [Text.UTF8Encoding]::new($false))
        $res = Invoke-Installer @('-Project', $projPartial, '-Uninstall')
        if ($res.ExitCode -ne 0) { throw "解除安裝失敗 (exit=$($res.ExitCode))：$($res.Output)" }
        if (-not (Test-Path -LiteralPath $plannerPath -PathType Leaf)) {
            throw '已修改的 devteam-planner.md 應被保留'
        }
        if ($res.Output -notmatch 'modified since installation') {
            throw "預期列出保留原因 modified since installation，實際：$($res.Output)"
        }
        if (Test-Path -LiteralPath (Join-Path $pluginPartial 'agents/devteam-lead.md')) {
            throw '未修改的 devteam-lead.md 應已被移除'
        }
        if (Test-Path -LiteralPath (Join-Path $pluginPartial 'plugin.json')) {
            throw '未修改的 plugin.json 應已被移除'
        }
    }

    # Test 7: Clean full uninstall removes directory completely
    Invoke-Check 'Test 7：未修改安裝完整解除安裝後清除所有檔案與空目錄' {
        $res = Invoke-Installer @('-Project', $projFull, '-Uninstall')
        if ($res.ExitCode -ne 0) { throw "完整解除安裝失敗 (exit=$($res.ExitCode))：$($res.Output)" }
        if (Test-Path -LiteralPath $pluginFull) {
            throw "預期已移除整個目錄 $pluginFull，但仍存在"
        }
    }
} finally {
    if (Test-Path -LiteralPath $tempBase) {
        Remove-Item -LiteralPath $tempBase -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Write-Host ''
Write-Host "總計：$passed 項通過，$failed 項失敗"
if ($failed -gt 0) { exit 1 }
exit 0
