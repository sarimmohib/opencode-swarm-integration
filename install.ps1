#Requires -Version 5.1
<#
.SYNOPSIS
    Installs the opencode swarm kit (agents + skills + /team command) on Windows.

.DESCRIPTION
    Native PowerShell installer with the same options as install.sh.
    Both -Option and --option spellings are accepted.

.NOTES
    Requires PowerShell 5.1+ and opencode 1.x or 2.x.
#>

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0

$KitDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$Stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$DryRun = $false
$Uninstall = $false
$Project = $false
$Dir = ''
$ConfigDir = ''
$Model = ''
$OrchestratorModel = ''
$SubagentModel = ''
$Variant = ''
$OrchestratorVariant = ''
$SubagentVariant = ''

function Write-Usage {
    @'
Installs the opencode swarm kit (agents + skills + /team command).

Usage: powershell -ExecutionPolicy Bypass -File install.ps1 [options]

Model (default: inherit your current session model everywhere)
  -Model M / --model M          pin ALL agents to M (provider/model, optional #variant)
  -OrchestratorModel M          pin only the orchestrator
  -SubagentModel M              pin only the four swarm-* workers
  (per-role options win over -Model)

Variant (reasoning effort; only meaningful on a pinned model)
  -Variant V                    variant for every pinned agent
  -OrchestratorVariant V        variant for the orchestrator only
  -SubagentVariant V            variant for the swarm-* workers only
  Use -Variant or an inline #variant, not both for the same role. An inline
  #variant is written as the V1 variant: field, not into model:.

Scope
  -Project [-Dir PATH]          install to [PATH|.]\.opencode\
  -ConfigDir PATH               override the global config dir
  (default: $env:OPENCODE_CONFIG_DIR, else $env:XDG_CONFIG_HOME\opencode,
   else %USERPROFILE%\.config\opencode)

Other
  -DryRun                       print what would change, touch nothing
  -Uninstall                    remove the kit's files from the selected scope
  -Help                         show this help

Existing files are backed up as FILE.bak-yyyyMMdd-HHmmss before being replaced.
'@
}

function Get-ArgValue {
    param([string]$Flag)
    $script:ArgIndex++
    if ($script:ArgIndex -ge $script:ArgList.Count) {
        throw "$Flag requires a value (try --help)"
    }
    return [string]$script:ArgList[$script:ArgIndex]
}

function Assert-Model {
    param([string]$Value, [string]$Flag)
    if ($Value -notmatch '^[^/\s]+/\S+$') {
        throw "$Flag must look like provider/model (optionally provider/model#variant): '$Value'"
    }
    if (([regex]::Matches($Value, '#')).Count -gt 1) {
        throw "$Flag has more than one '#' (expected provider/model#variant): '$Value'"
    }
    if ($Value -match '^[^/]*#') {
        throw "$Flag has an invalid provider (contains '#'): '$Value'"
    }
    if ($Value -match '/#') {
        throw "$Flag has an empty model before '#variant': '$Value'"
    }
    if ($Value -match '#$') {
        throw "$Flag has an empty variant after '#': '$Value'"
    }
}

function Test-SameFile {
    param([string]$A, [string]$B)
    if (-not (Test-Path -LiteralPath $B)) { return $false }
    $ha = (Get-FileHash -LiteralPath $A -Algorithm SHA256).Hash
    $hb = (Get-FileHash -LiteralPath $B -Algorithm SHA256).Hash
    return ($ha -eq $hb)
}

function Install-File {
    param([string]$Src, [string]$Dest)
    if ($script:DryRun) {
        Write-Host "would install: $Dest"
        return
    }
    $parent = Split-Path -Parent $Dest
    if ($parent -and -not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Force -Path $parent | Out-Null
    }
    if ((Test-Path -LiteralPath $Dest) -and -not (Test-SameFile -A $Src -B $Dest)) {
        $bak = "$Dest.bak-$script:Stamp"
        $i = 1
        while (Test-Path -LiteralPath $bak) {
            $bak = "$Dest.bak-$script:Stamp-$i"
            $i++
        }
        Copy-Item -LiteralPath $Dest -Destination $bak
        Write-Host "backed up: $Dest -> $bak"
    }
    Copy-Item -LiteralPath $Src -Destination $Dest -Force
    Write-Host "installed: $Dest"
}

function Install-Tree {
    param([string]$SrcDir, [string]$DestDir)
    if (-not (Test-Path -LiteralPath $SrcDir)) { throw "missing kit directory: $SrcDir" }
    Get-ChildItem -LiteralPath $SrcDir -Recurse -File |
        Where-Object { $_.Name -ne '.DS_Store' } |
        ForEach-Object {
            $rel = $_.FullName.Substring($SrcDir.Length).TrimStart([char[]]@('\', '/'))
            Install-File -Src $_.FullName -Dest (Join-Path $DestDir $rel)
        }
}

function Set-Frontmatter {
    param([string]$File, [string]$Key, [string]$Value)
    $lines = New-Object 'System.Collections.Generic.List[string]'
    foreach ($line in [System.IO.File]::ReadAllLines($File, [System.Text.Encoding]::UTF8)) {
        $lines.Add($line)
    }
    $end = -1
    $seen = 0
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -eq '---') {
            $seen++
            if ($seen -eq 2) { $end = $i; break }
        }
    }
    if ($end -lt 0) { throw "no frontmatter found in $File" }
    $found = -1
    for ($i = 0; $i -lt $end; $i++) {
        if ($lines[$i].StartsWith($Key + ': ')) { $found = $i; break }
    }
    if ($found -ge 0) {
        $lines[$found] = $Key + ': ' + $Value
    } else {
        $lines.Insert($end, ($Key + ': ' + $Value))
    }
    $nl = [string][char]10
    $text = ($lines -join $nl) + $nl
    $enc = New-Object System.Text.UTF8Encoding -ArgumentList $false
    [System.IO.File]::WriteAllText($File, $text, $enc)
}

function Invoke-Uninstall {
    $removed = 0
    $files = @(
        (Join-Path $script:Base 'agents\orchestrator.md'),
        (Join-Path $script:Base 'commands\team.md')
    )
    $agentDir = Join-Path $script:Base 'agents'
    $files += @(Get-ChildItem -Path $agentDir -Filter 'swarm-*.md' -File -ErrorAction SilentlyContinue |
        ForEach-Object { $_.FullName })
    foreach ($f in $files) {
        if (-not (Test-Path -LiteralPath $f)) { continue }
        if ($script:DryRun) {
            Write-Host "would remove: $f"
        } else {
            Remove-Item -LiteralPath $f -Force
            Write-Host "removed: $f"
        }
        $removed++
    }
    foreach ($name in @('swarm-orchestration', 'task-decomposition', 'review-verdict')) {
        $d = Join-Path (Join-Path $script:Base 'skills') $name
        if (-not (Test-Path -LiteralPath $d)) { continue }
        if ($script:DryRun) {
            Write-Host "would remove: $d\"
        } else {
            Remove-Item -LiteralPath $d -Recurse -Force
            Write-Host "removed: $d\"
        }
        $removed++
    }
    if ($removed -eq 0) {
        Write-Host "nothing to remove in $($script:Base)"
    } elseif (-not $script:DryRun) {
        foreach ($sub in @('agents', 'skills', 'commands')) {
            $p = Join-Path $script:Base $sub
            if ((Test-Path -LiteralPath $p) -and -not (Get-ChildItem -LiteralPath $p -Force)) {
                Remove-Item -LiteralPath $p -Force
            }
        }
        Write-Host ''
        Write-Host 'Backups (*.bak-*) were left in place.'
    }
}

try {
    $script:ArgList = @($args)
    $script:ArgIndex = 0
    while ($script:ArgIndex -lt $script:ArgList.Count) {
        $a = [string]$script:ArgList[$script:ArgIndex]
        switch -Regex ($a) {
            '^(--model|-Model)$'                  { $Model = Get-ArgValue $a }
            '^(--orchestrator-model|-OrchestratorModel)$' { $OrchestratorModel = Get-ArgValue $a }
            '^(--subagent-model|-SubagentModel)$' { $SubagentModel = Get-ArgValue $a }
            '^(--variant|-Variant)$'              { $Variant = Get-ArgValue $a }
            '^(--orchestrator-variant|-OrchestratorVariant)$' { $OrchestratorVariant = Get-ArgValue $a }
            '^(--subagent-variant|-SubagentVariant)$' { $SubagentVariant = Get-ArgValue $a }
            '^(--dir|-Dir)$'                      { $Dir = Get-ArgValue $a }
            '^(--config-dir|-ConfigDir)$'         { $ConfigDir = Get-ArgValue $a }
            '^(--project|-Project)$'              { $Project = $true }
            '^(--global|-Global)$'                { $Project = $false }
            '^(--dry-run|-DryRun)$'               { $DryRun = $true }
            '^(--uninstall|-Uninstall)$'          { $Uninstall = $true }
            '^(--help|-Help|-h)$'                 { Write-Usage; exit 0 }
            default { throw "unknown arg: $a (try --help)" }
        }
        $script:ArgIndex++
    }

    if ($Dir -and -not $Project) {
        throw "-Dir only applies with -Project (try: -Project -Dir '$Dir')"
    }
    if ($ConfigDir -and $Project) {
        throw "-ConfigDir and -Project are mutually exclusive"
    }

    if ($ConfigDir) {
        $Base = $ConfigDir
    } elseif ($Project) {
        $root = $Dir
        if (-not $root) { $root = (Get-Location).Path }
        $Base = Join-Path $root '.opencode'
    } elseif ($env:OPENCODE_CONFIG_DIR) {
        $Base = $env:OPENCODE_CONFIG_DIR
    } elseif ($env:XDG_CONFIG_HOME) {
        $Base = Join-Path $env:XDG_CONFIG_HOME 'opencode'
    } else {
        $Base = Join-Path $HOME '.config\opencode'
    }

    if ($Uninstall) {
        Invoke-Uninstall
        exit 0
    }

    if ($Model) { Assert-Model -Value $Model -Flag '--model' }
    if ($OrchestratorModel) { Assert-Model -Value $OrchestratorModel -Flag '--orchestrator-model' }
    if ($SubagentModel) { Assert-Model -Value $SubagentModel -Flag '--subagent-model' }

    foreach ($d in @('agents', 'skills', 'commands')) {
        $p = Join-Path $KitDir $d
        if (-not (Test-Path -LiteralPath $p)) {
            throw "missing $p (run install.ps1 from the cloned repo)"
        }
    }

    $tmp = Join-Path ([System.IO.Path]::GetTempPath()) ('swarm-kit-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $tmp | Out-Null
    try {
        foreach ($d in @('agents', 'skills', 'commands')) {
            Copy-Item -LiteralPath (Join-Path $KitDir $d) -Destination $tmp -Recurse
        }

        $orch = Join-Path $tmp 'agents\orchestrator.md'
        $workers = @(Get-ChildItem -LiteralPath (Join-Path $tmp 'agents') -Filter 'swarm-*.md' -File)

        $orchPin = $OrchestratorModel
        if (-not $orchPin) { $orchPin = $Model }
        $subPin = $SubagentModel
        if (-not $subPin) { $subPin = $Model }

        function Split-Model {
            param([string]$Value)
            if (-not $Value) { return @{ Model = ''; Variant = '' } }
            $idx = $Value.IndexOf('#')
            if ($idx -lt 0) { return @{ Model = $Value; Variant = '' } }
            return @{ Model = $Value.Substring(0, $idx); Variant = $Value.Substring($idx + 1) }
        }

        $orchSplit = Split-Model -Value $orchPin
        $subSplit = Split-Model -Value $subPin
        $orchModel = $orchSplit.Model
        $subModel = $subSplit.Model
        $orchInline = $orchSplit.Variant
        $subInline = $subSplit.Variant

        if ($orchInline -and ($OrchestratorVariant -or $Variant)) {
            throw "conflicting orchestrator variant: inline '#$orchInline' and a variant flag"
        }
        if ($subInline -and ($SubagentVariant -or $Variant)) {
            throw "conflicting subagent variant: inline '#$subInline' and a variant flag"
        }

        $orchVar = $orchInline
        if (-not $orchVar) { $orchVar = $OrchestratorVariant }
        if (-not $orchVar) { $orchVar = $Variant }
        $subVar = $subInline
        if (-not $subVar) { $subVar = $SubagentVariant }
        if (-not $subVar) { $subVar = $Variant }

        if ($orchModel) { Set-Frontmatter -File $orch -Key 'model' -Value $orchModel }
        if ($subModel) {
            foreach ($f in $workers) { Set-Frontmatter -File $f.FullName -Key 'model' -Value $subModel }
        }

        if ($orchVar) {
            if ($orchModel) {
                Set-Frontmatter -File $orch -Key 'variant' -Value $orchVar
            } else {
                Write-Host 'note: no orchestrator model pinned - variant ignored (inherited agents follow your session variant)'
            }
        }
        if ($subVar) {
            if ($subModel) {
                foreach ($f in $workers) { Set-Frontmatter -File $f.FullName -Key 'variant' -Value $subVar }
            } else {
                Write-Host 'note: no subagent model pinned - variant ignored (inherited agents follow your session variant)'
            }
        }

        if (-not $orchModel -and -not $subModel) {
            Write-Host 'models: inherit current session model (orchestrator + subagents)'
        } else {
            $o = 'inherit (session)'
            if ($orchModel) {
                $o = $orchModel
                if ($orchVar) { $o = "$o (variant: $orchVar)" }
            }
            $s = 'inherit (session)'
            if ($subModel) {
                $s = $subModel
                if ($subVar) { $s = "$s (variant: $subVar)" }
            }
            Write-Host "models: orchestrator -> $o"
            Write-Host "models: subagents    -> $s"
        }

        Install-Tree -SrcDir (Join-Path $tmp 'agents') -DestDir (Join-Path $Base 'agents')
        foreach ($d in Get-ChildItem -LiteralPath (Join-Path $tmp 'skills') -Directory) {
            Install-Tree -SrcDir $d.FullName -DestDir (Join-Path (Join-Path $Base 'skills') $d.Name)
        }
        Install-Tree -SrcDir (Join-Path $tmp 'commands') -DestDir (Join-Path $Base 'commands')
    } finally {
        Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }

    $undo = ''
    if ($ConfigDir) {
        $undo = "-ConfigDir '$ConfigDir'"
    } elseif ($Project) {
        $undo = '-Project'
        if ($Dir) { $undo = "$undo -Dir '$Dir'" }
    }
    $undoCmd = 'powershell -ExecutionPolicy Bypass -File install.ps1'
    if ($undo) { $undoCmd = "$undoCmd $undo" }

    Write-Host ''
    Write-Host "Installed to: $Base"
    Write-Host "Remove later with: $undoCmd -Uninstall"
    Write-Host ''
    Write-Host 'Next steps:'
    Write-Host '  1. Restart opencode (1.x). On 2.x, commands/config reload automatically.'
    Write-Host '  2. Verify:'
    Write-Host "       1.x: opencode agent list | Select-String 'orchestrator|swarm-'"
    Write-Host '       2.x: opencode debug agents'
    Write-Host '  3. Optional: pin a global default model - see opencode.jsonc.snippet.'
} catch {
    Write-Host "error: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
