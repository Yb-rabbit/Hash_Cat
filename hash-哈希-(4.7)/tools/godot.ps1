#!/usr/bin/env pwsh
# Generic Godot launcher (Windows PowerShell).
# Finds a Godot executable, points --path at the project root, forwards the rest.
#
#   .\tools\godot.ps1 --headless --script res://tests/test_rules.gd
#   .\tools\godot.ps1 res://scenes/Main.tscn -- --endless
#   .\tools\godot.ps1 --script res://tools/shot_house3d.gd -- --shot=shots/over.png --when=over
#
# Lookup order:
#   $env:GODOT_PATH -> $env:GODOT4_PATH -> $env:GODOT_EXE
#   -> godot4 / godot / godot.exe on PATH
#   -> common Windows install dirs (%LOCALAPPDATA%\Programs\Godot*, %ProgramFiles%\Godot*)
# Pick a version:  setx GODOT_PATH "<path to godot exe>"
# Any --path given by the caller is dropped: the project root always wins.
# Set $env:GODOT_LAUNCHER_VERBOSE=1 to see the resolved exe and arguments.
#
# NOTE: keep this file pure ASCII. Windows PowerShell 5.1 decodes a BOM-less
# script with the system ANSI code page, so non-ASCII comments break parsing.

$ErrorActionPreference = 'Stop'

# tools/ lives one level below the project root, so docs never need "cd".
$root = Split-Path -Parent $PSScriptRoot

function Find-GodotExe {
    foreach ($k in @('GODOT_PATH', 'GODOT4_PATH', 'GODOT_EXE')) {
        $v = [Environment]::GetEnvironmentVariable($k)
        if ($v -and (Test-Path -LiteralPath $v -PathType Leaf)) { return $v }
    }
    foreach ($n in @('godot4', 'godot', 'godot.exe', 'godot4.exe')) {
        $c = Get-Command $n -ErrorAction SilentlyContinue
        if ($c -and $c.Source) { return $c.Source }
    }
    $globs = @()
    if ($env:LOCALAPPDATA) { $globs += (Join-Path $env:LOCALAPPDATA 'Programs\Godot*\Godot*.exe') }
    if ($env:PROGRAMFILES) { $globs += (Join-Path $env:PROGRAMFILES 'Godot*\Godot*.exe') }
    if (${env:ProgramFiles(x86)}) { $globs += (Join-Path ${env:ProgramFiles(x86)} 'Godot*\Godot*.exe') }
    foreach ($g in $globs) {
        $hit = Get-ChildItem -Path $g -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($hit) { return $hit.FullName }
    }
    return $null
}

$exe = Find-GodotExe
if (-not $exe) {
    Write-Host 'Godot executable not found. Either:' -ForegroundColor Yellow
    Write-Host '  1) setx GODOT_PATH "<path to godot exe>"'
    Write-Host '  2) put Godot on PATH (command name godot or godot4)'
    exit 1
}

# Drop the caller's --path (two of them would fight), keep everything else
# untouched, including user args after "--".
# NOTE: $args only holds values when the script has NO param() block - do not
# add one and do not rename it.
$pass = New-Object System.Collections.Generic.List[string]
for ($i = 0; $i -lt $args.Count; $i++) {
    $a = [string]$args[$i]
    if ($a -eq '--path') { $i++; continue }
    if ($a -like '--path=*') { continue }
    $pass.Add($a)
}

if ($env:GODOT_LAUNCHER_VERBOSE) {
    Write-Host "[godot] exe=$exe"
    Write-Host "[godot] root=$root"
    Write-Host "[godot] args=$($pass -join ' ')"
}

# Build the argument list explicitly and hand it to Start-Process: splatting a
# List / object[] onto an external exe is not reliable under Windows PowerShell
# 5.1 (the list gets truncated, so "--script" never reaches Godot).
$exeArgs = @('--path', $root) + $pass.ToArray()
$proc = Start-Process -FilePath $exe -ArgumentList $exeArgs -NoNewWindow -Wait -PassThru
exit $proc.ExitCode
