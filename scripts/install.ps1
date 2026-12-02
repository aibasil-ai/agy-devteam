# agy-devteam installer — installs the agy-devteam plugin for Google Antigravity App (Windows).
# Package layout expected relative to this script: ../plugins/agy-devteam
# Usage: install.ps1 [-Global | -Project [path]] [-Roles id,id...] [-Force]
#                    [-Uninstall [-Roles id,id...]] [-Help]
# (Both -Flag and --flag spellings are accepted.)

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$ErrorActionPreference = 'Stop'

$Script:ScriptDir = $PSScriptRoot
$Script:SourcePluginDir = [IO.Path]::GetFullPath((Join-Path (Split-Path -Parent $Script:ScriptDir) 'plugins/agy-devteam'))
$Script:ManifestName = '.agy-devteam-manifest.sha256'
$Script:CoreFiles = @(
    'plugin.json',
    'README.md',
    'assets/logo.svg',
    'rules/AGENTS.md',
    'skills/devteam/SKILL.md'
)

$Script:Scope = ''
$Script:ProjectDir = ''
$Script:RolesSpecified = $false
$Script:Uninstall = $false
$Script:Force = $false
$Script:ScopeRoot = ''
$Script:PluginDir = ''
$Script:AllRoles = @()      # full role ids, e.g. devteam-lead
$Script:RoleDesc = @()
$Script:Requested = @()
$Script:Selected = @()

function Show-Usage {
@"
Usage: install.ps1 [-Global | -Project [path]] [-Roles id,id...] [-Force]
                   [-Uninstall [-Roles id,id...]] [-Help]

Installs or uninstalls the agy-devteam plugin for Google Antigravity App.
  -Global           Install to ~/.gemini/config/plugins/agy-devteam
  -Project [path]   Install to <path>/.agents/plugins/agy-devteam (default: current directory)
  -Roles id,id...   Comma-separated roles (e.g. lead,reviewer,tester or devteam-lead)
  -Force            Overwrite modified files without prompting
  -Uninstall        Safely uninstall the plugin (or only specified -Roles)
  -Help             Show this help

Without scope flags in an interactive terminal, the installer prompts interactively.
"@
}

function Test-Interactive {
    return ([Environment]::UserInteractive -and -not [Console]::IsInputRedirected)
}

function Get-PathItem($path) {
    try { Get-Item -LiteralPath $path -Force -ErrorAction Stop }
    catch [System.Management.Automation.ItemNotFoundException] { return }
}

function Resolve-RoleId([string]$raw) {
    $id = $raw.Trim()
    if (-not $id) { throw 'error: empty role id in -Roles' }
    if ($id -cnotmatch '\A[A-Za-z0-9][A-Za-z0-9_-]*\z') {
        throw "error: invalid role id '$id' in -Roles"
    }
    if (-not $id.StartsWith('devteam-', [System.StringComparison]::Ordinal)) {
        $id = 'devteam-' + $id
    }
    $id
}

function Parse-RoleIds($list) {
    $Script:Requested = @()
    foreach ($part in (([string[]]$list -join ',') -split ',')) {
        $id = Resolve-RoleId $part
        if ($Script:Requested -ccontains $id) { continue }
        if ($Script:Requested -contains $id) {
            throw "error: conflicting role ID casing in -Roles: $id"
        }
        $Script:Requested += $id
    }
}

function Load-Roles {
    $agentsSrc = Join-Path $Script:SourcePluginDir 'agents'
    if (-not (Test-Path -LiteralPath $agentsSrc -PathType Container)) {
        throw "error: source agents directory not found: $agentsSrc"
    }
    $files = Get-ChildItem -LiteralPath $agentsSrc -Filter 'devteam-*.md' -File -ErrorAction SilentlyContinue
    if (-not $files) {
        throw "error: no agent files (devteam-*.md) found in $agentsSrc"
    }
    $Script:AllRoles = @()
    $Script:RoleDesc = @()
    foreach ($f in ($files | Sort-Object Name)) {
        $d = ''
        foreach ($line in (Get-Content -LiteralPath $f.FullName -Encoding UTF8)) {
            if ($line -match '^description:\s*(.*)$') { $d = $Matches[1].Trim(); break }
        }
        $Script:AllRoles += $f.BaseName
        $Script:RoleDesc += $d
    }
}

function Resolve-Scope {
    $globalBase = Join-Path $HOME '.gemini/config/plugins'
    if (-not $Script:Scope) {
        if (-not (Test-Interactive)) {
            throw 'error: no scope selected (use -Global or -Project)'
        }
        $ans = Read-Host "Install scope - [g]lobal ($globalBase\agy-devteam) or [p]roject (.agents\plugins\agy-devteam)?"
        if ($ans -match '^[gG]') { $Script:Scope = 'global' }
        elseif ($ans -match '^[pP]') { $Script:Scope = 'project' }
        else { throw 'error: no scope selected (use -Global or -Project)' }
    }

    if ($Script:Scope -eq 'global') {
        $Script:ScopeRoot = (Get-Item -LiteralPath $HOME -Force).FullName
        $Script:PluginDir = Join-Path $Script:ScopeRoot '.gemini/config/plugins/agy-devteam'
    } else {
        if (-not $Script:ProjectDir -and (Test-Interactive)) {
            $p = Read-Host 'Project path [Enter = current directory]'
            if ($p) {
                $p = $p.Trim()
                if ($p.StartsWith('~')) { $p = $p -replace '^~', $HOME }
                $Script:ProjectDir = $p
            }
        }
        $proj = if ($Script:ProjectDir) { $Script:ProjectDir } else { (Get-Location).Path }
        if (-not (Test-Path -LiteralPath $proj -PathType Container)) {
            throw "error: project path does not exist: $proj"
        }
        $Script:ScopeRoot = (Get-Item -LiteralPath $proj -Force).FullName
        $Script:PluginDir = Join-Path $Script:ScopeRoot '.agents/plugins/agy-devteam'
    }
}

function Assert-SafePluginDir {
    $components = if ($Script:Scope -eq 'global') { @('.gemini', 'config', 'plugins', 'agy-devteam') }
                  else { @('.agents', 'plugins', 'agy-devteam') }
    $path = $Script:ScopeRoot
    $root = Get-PathItem $path
    if (-not $root -or -not $root.PSIsContainer -or ($root.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw "error: unsafe root directory: $path"
    }
    foreach ($component in $components) {
        $path = Join-Path $path $component
        $item = Get-PathItem $path
        if ($item -and (-not $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint))) {
            throw "error: unsafe plugin directory: $path"
        }
    }
}

function Assert-SafeTargetPath([string]$relPosix) {
    $parts = $relPosix -split '/'
    $cur = $Script:PluginDir
    for ($i = 0; $i -lt $parts.Count; $i++) {
        $cur = Join-Path $cur $parts[$i]
        $item = Get-PathItem $cur
        if (-not $item) { continue }
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
            throw "error: unsafe symlink or reparse point: $cur"
        }
        $isLast = ($i -eq ($parts.Count - 1))
        if ($isLast -and $item.PSIsContainer) {
            throw "error: expected file but found directory: $cur"
        }
        if ((-not $isLast) -and (-not $item.PSIsContainer)) {
            throw "error: expected directory but found file: $cur"
        }
    }
}

function Get-FileSha256([string]$path) {
    (Get-FileHash -LiteralPath $path -Algorithm SHA256 -ErrorAction Stop).Hash.ToLowerInvariant()
}

function Read-Manifest {
    $map = @{}
    $manifestPath = Join-Path $Script:PluginDir $Script:ManifestName
    $item = Get-PathItem $manifestPath
    if (-not $item) { return $map }
    if ($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw "error: unsafe manifest file: $manifestPath"
    }
    foreach ($line in ([IO.File]::ReadAllLines($manifestPath, [Text.Encoding]::UTF8))) {
        if (-not $line) { continue }
        if ($line -cmatch '\Aagy-devteam-v1 ([0-9a-f]{64}) ([^\r\n]+)\z') {
            $map[$Matches[2]] = $Matches[1]
        }
    }
    $map
}

function Write-Manifest($map) {
    $manifestPath = Join-Path $Script:PluginDir $Script:ManifestName
    Assert-SafePluginDir
    if ($map.Count -eq 0) {
        if (Get-PathItem $manifestPath) {
            [IO.File]::Delete($manifestPath)
        }
        return
    }
    $lines = New-Object System.Collections.Generic.List[string]
    foreach ($k in ($map.Keys | Sort-Object)) {
        $lines.Add("agy-devteam-v1 $($map[$k]) $k")
    }
    $content = ($lines -join "`n") + "`n"
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($content)
    $temp = Join-Path $Script:PluginDir ('.agy-devteam-manifest.tmp.' + [guid]::NewGuid().ToString('N'))
    $stream = [IO.File]::Open($temp, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
    try {
        try { $stream.Write($bytes, 0, $bytes.Length) }
        finally { $stream.Dispose() }
        if (Get-PathItem $manifestPath) {
            [IO.File]::Replace($temp, $manifestPath, [NullString]::Value)
        } else {
            [IO.File]::Move($temp, $manifestPath)
        }
    } finally {
        if (Test-Path -LiteralPath $temp) { [IO.File]::Delete($temp) }
    }
}

function Show-RoleMenu {
    Write-Host 'Available roles:'
    for ($i = 0; $i -lt $Script:AllRoles.Count; $i++) {
        Write-Host ("  {0,2}) {1} {2}" -f ($i + 1), $Script:AllRoles[$i].PadRight(21), $Script:RoleDesc[$i])
    }
}

function Parse-Selection {
    if ($Script:RolesSpecified) {
        foreach ($id in $Script:Requested) {
            $hit = @($Script:AllRoles | Where-Object { $_ -ceq $id })
            if ($hit.Count -eq 0) {
                throw "error: unknown role '$id'. valid roles: $($Script:AllRoles -join ', ')"
            }
            $Script:Selected += $hit[0]
        }
        return
    }
    if (-not (Test-Interactive)) {
        Write-Host 'non-interactive: installing all roles (use -Roles to choose)'
        $Script:Selected = @($Script:AllRoles)
        return
    }
    Show-RoleMenu
    $input_ = Read-Host 'Select roles by number (e.g. 1,3,5) or press Enter for all'
    $input_ = $input_.Replace(' ', '')
    if (-not $input_ -or $input_.ToLower() -eq 'all') {
        $Script:Selected = @($Script:AllRoles)
        return
    }
    foreach ($n in ($input_ -split ',')) {
        $num = 0
        if (-not [int]::TryParse($n, [ref]$num)) { throw "error: invalid selection: $n" }
        if ($num -lt 1 -or $num -gt $Script:AllRoles.Count) { throw "error: selection out of range: $n" }
        $role = $Script:AllRoles[$num - 1]
        if ($Script:Selected -notcontains $role) {
            $Script:Selected += $role
        }
    }
}

function Copy-PluginFile([string]$relPosix, $manifest) {
    $relNative = $relPosix -replace '/', [IO.Path]::DirectorySeparatorChar
    $src = Join-Path $Script:SourcePluginDir $relNative
    $dst = Join-Path $Script:PluginDir $relNative
    if (-not (Test-Path -LiteralPath $src -PathType Leaf)) {
        throw "error: missing source file: $src"
    }

    Assert-SafePluginDir
    Assert-SafeTargetPath $relPosix

    $srcHash = Get-FileSha256 $src
    $existing = Get-PathItem $dst
    if ($existing) {
        $dstHash = Get-FileSha256 $dst
        if ($dstHash -ceq $srcHash) {
            $manifest[$relPosix] = $srcHash
            Write-Host "  ${relPosix}: already installed, skipped"
            return
        }
        $overwrite = $false
        if ($Script:Force) {
            $overwrite = $true
        } elseif (Test-Interactive) {
            $ans = Read-Host "  ${relPosix}: modified at destination, overwrite? [y/N]"
            $overwrite = ($null -ne $ans -and $ans.Trim() -cmatch '\A[yY]\z')
        }
        if (-not $overwrite) {
            Write-Host "  ${relPosix}: skipped (kept existing modified file)"
            return
        }
    }

    $dstParent = Split-Path -Parent $dst
    [IO.Directory]::CreateDirectory($dstParent) | Out-Null
    Assert-SafePluginDir
    Assert-SafeTargetPath $relPosix

    $temp = Join-Path $dstParent ('.agy-devteam-write.' + [guid]::NewGuid().ToString('N'))
    $bytes = [IO.File]::ReadAllBytes($src)
    $stream = [IO.File]::Open($temp, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
    try {
        try { $stream.Write($bytes, 0, $bytes.Length) }
        finally { $stream.Dispose() }
        if (Get-PathItem $dst) {
            [IO.File]::Replace($temp, $dst, [NullString]::Value)
        } else {
            [IO.File]::Move($temp, $dst)
        }
    } finally {
        if (Test-Path -LiteralPath $temp) { [IO.File]::Delete($temp) }
    }

    $manifest[$relPosix] = $srcHash
    Write-Host "  ${relPosix}: installed"
}

function Remove-EmptyDirs([string]$dir) {
    if (-not (Test-Path -LiteralPath $dir -PathType Container)) { return }
    foreach ($sub in (Get-ChildItem -LiteralPath $dir -Directory -Force)) {
        if ($sub.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
        Remove-EmptyDirs $sub.FullName
    }
    $entries = @(Get-ChildItem -LiteralPath $dir -Force)
    if ($entries.Count -eq 0) {
        try { [IO.Directory]::Delete($dir, $false) } catch {}
    }
}

function Remove-Plugin {
    Assert-SafePluginDir
    if (-not (Get-PathItem $Script:PluginDir)) {
        Write-Host "nothing to uninstall at $($Script:PluginDir)"
        return
    }

    $manifest = Read-Manifest
    $targets = New-Object System.Collections.Generic.List[string]

    if ($Script:RolesSpecified) {
        foreach ($id in $Script:Requested) {
            $rel = "agents/$id.md"
            $packaged = Test-Path -LiteralPath (Join-Path $Script:SourcePluginDir "agents/$id.md") -PathType Leaf
            $installed = Get-PathItem (Join-Path $Script:PluginDir "agents/$id.md")
            if (-not $packaged -and -not $installed -and -not $manifest.ContainsKey($rel)) {
                throw "error: unknown role '$id' (not packaged or installed in this scope)"
            }
            if (-not $targets.Contains($rel)) { $targets.Add($rel) }
        }
    } else {
        $seen = @{}
        foreach ($k in ($manifest.Keys | Sort-Object)) {
            $seen[$k] = $true
            $targets.Add($k)
        }
        $agentsDir = Join-Path $Script:PluginDir 'agents'
        $agentsDirItem = Get-PathItem $agentsDir
        if ($agentsDirItem -and $agentsDirItem.PSIsContainer -and -not ($agentsDirItem.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            foreach ($item in (Get-ChildItem -LiteralPath $agentsDir -Force | Sort-Object Name)) {
                if ($item.Name -clike 'devteam-*.md' -and (-not $item.PSIsContainer)) {
                    $rel = "agents/$($item.Name)"
                    if (-not $seen.ContainsKey($rel)) {
                        $seen[$rel] = $true
                        $targets.Add($rel)
                    }
                }
            }
        }
    }

    $kept = @()
    $interactive = Test-Interactive
    foreach ($rel in $targets) {
        $relNative = $rel -replace '/', [IO.Path]::DirectorySeparatorChar
        $fullPath = Join-Path $Script:PluginDir $relNative
        $item = Get-PathItem $fullPath
        if (-not $item) {
            if ($manifest.ContainsKey($rel)) { $manifest.Remove($rel) }
            Write-Host "  ${rel}: not installed"
            continue
        }
        if ($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            $kept += "${rel}: not a regular file"
            continue
        }
        $currentHash = ''
        try { $currentHash = Get-FileSha256 $fullPath }
        catch {
            $kept += "${rel}: content could not be verified before deletion"
            continue
        }

        $expected = if ($manifest.ContainsKey($rel)) { $manifest[$rel] } else { $null }
        $automatic = ($null -ne $expected) -and ($currentHash -ceq $expected)
        $remove = $automatic -or $Script:Force
        $reason = if ($expected) { 'modified since installation' } else { 'no valid install record (custom or manual install)' }

        if (-not $remove -and $interactive) {
            try {
                $ans = Read-Host "  ${rel}: $reason; delete? [y/N]"
                $remove = ($null -ne $ans -and $ans.Trim() -cmatch '\A[yY]\z')
            } catch {
                $interactive = $false
            }
        }
        if (-not $remove) {
            $kept += "${rel}: $reason"
            continue
        }
        if ($item.IsReadOnly) {
            $kept += "${rel}: file is read-only; file attributes were not changed"
            continue
        }
        try {
            Assert-SafeTargetPath $rel
            [IO.File]::Delete($fullPath)
            if ($manifest.ContainsKey($rel)) { $manifest.Remove($rel) }
            Write-Host "  ${rel}: removed"
        } catch {
            $kept += "${rel}: could not safely remove ($($_.Exception.GetBaseException().Message))"
        }
    }

    Write-Manifest $manifest

    if ($kept.Count -gt 0) {
        Write-Host 'Kept files:'
        foreach ($entry in $kept) { Write-Host "  $entry" }
    }

    if (-not $Script:RolesSpecified) {
        Remove-EmptyDirs $Script:PluginDir
        if (-not (Test-Path -LiteralPath $Script:PluginDir)) {
            Write-Host "removed $($Script:PluginDir)"
        }
    } else {
        $agentsDir = Join-Path $Script:PluginDir 'agents'
        Remove-EmptyDirs $agentsDir
    }
}

function Main([object[]]$CliArgs) {
    for ($i = 0; $i -lt $CliArgs.Count; $i++) {
        $t = (($CliArgs[$i] -replace '^-+', '').ToLower()) -replace '[-_]', ''
        switch ($t) {
            'global' { $Script:Scope = 'global' }
            'project' {
                $Script:Scope = 'project'
                if ($i + 1 -lt $CliArgs.Count -and $CliArgs[$i + 1] -notmatch '^-') {
                    $Script:ProjectDir = $CliArgs[$i + 1]
                    $i++
                }
            }
            'roles' {
                if ($i + 1 -ge $CliArgs.Count) { throw 'error: -Roles requires an argument' }
                Parse-RoleIds $CliArgs[$i + 1]
                $Script:RolesSpecified = $true
                $i++
            }
            'force' { $Script:Force = $true }
            'uninstall' { $Script:Uninstall = $true }
            'help' { Show-Usage; return }
            'h' { Show-Usage; return }
            default { throw "error: unknown argument: $($CliArgs[$i])" }
        }
    }

    Resolve-Scope
    if ($Script:Uninstall) {
        Remove-Plugin
        Write-Host 'done.'
        return
    }

    Load-Roles
    Parse-Selection
    if ($Script:Selected.Count -eq 1 -and $Script:Selected[0] -eq 'devteam-lead') {
        Write-Host 'warning: devteam-lead installed without team members'
    }

    Assert-SafePluginDir
    [IO.Directory]::CreateDirectory($Script:PluginDir) | Out-Null
    $manifest = Read-Manifest

    Write-Host "Installing agy-devteam into: $($Script:PluginDir)"
    foreach ($rel in $Script:CoreFiles) {
        Copy-PluginFile $rel $manifest
    }
    foreach ($role in $Script:Selected) {
        Copy-PluginFile "agents/$role.md" $manifest
    }
    Write-Manifest $manifest

    Write-Host ''
    Write-Host 'Next steps in Google Antigravity App:'
    Write-Host '  1. Open Skills & Customizations and confirm "DevTeam Agent Team" (agy-devteam) is enabled.'
    Write-Host '  2. Type /devteam in chat, or switch your main agent to devteam-lead (or any devteam-* role).'
    Write-Host 'done.'
}

Main $args
