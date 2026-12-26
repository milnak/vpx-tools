<#
Backup Visual Pinball table folder

Creates a list of instructions to backup the Visual Pinball table folder

Usage:
    mkdir tables
    cd tables
    '.\BackupTableFolder.ps1' -TablePath 'C:\VisualPinball\Tables' | ForEach-Object { Invoke-Expression $_ }
#>
param(
    [string]$TablePath
)

$tables = Get-ChildItem -Recurse -File -Include '*.vpx' $TablePath
$tablesCount = $tables.Count
if ($tablesCount -eq 0) {
    Write-Warning "No tables found in '$TablePath'"
    return
}

# This allows Resolve-Path -Relative to work correctly.
Push-Location $TablePath

$tableIndex = 0

try {
    $instructionList = @()
    foreach ($table in $tables) {
        $directoryName = $table.DirectoryName
        $relativePath = Resolve-Path -Relative -LiteralPath $directoryName

        $instructionList += "Write-Host -ForegroundColor Cyan ""Processing: $($table.BaseName) ($($tableIndex + 1)/$tablesCount)"""
        $instructionList += "New-Item -Path ""$relativePath"" -ItemType Directory -Verbose | Out-Null"

        Get-ChildItem -LiteralPath $directoryName -File | Where-Object Extension -in '.vpx', '.info', '.directb2s' | ForEach-Object {
            $instructionList += "Copy-Item -LiteralPath ""$($_.FullName)"" -Destination ""$relativePath"" -Verbose"
        }

        # only include select subfolders (skip "cache", "user", "nvram", "pinmame\cfg", "pinmame\user", etc.)
        $subfolders = @("medias", "pinmame\roms", "scripts")
        foreach ($subfolder in $subfolders) {
            $path = Join-Path -Path $relativePath -ChildPath $subfolder
            if (Test-Path -LiteralPath $path -PathType Container) {
                $instructionList += "New-Item -Path ""$path"" -ItemType Directory -Verbose| Out-Null"
                if (Test-Path $path) {
                    $instructionList += Get-ChildItem -Recurse -File -LiteralPath $path | ForEach-Object {
                        "Copy-Item -LiteralPath ""$($_.FullName)"" -Destination ""$path"" -Verbose"
                    }
                }
            }
        }

        $tableIndex++
    }
}
catch {
    Write-Error $_
}
finally {
    Pop-Location
}

# These instructions should be run in the desired backup folder.
$instructionList
