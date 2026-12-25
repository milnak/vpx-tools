<#
.DESCRIPTION
Parses the VPX log for errors and messages related to each table.

.EXAMPLE
./audit-vpx-tables.ps1 | Tee-Object -FilePath 'audit-vpx-tables-output.txt'

Categorize issues by table:

$output = Get-Content '.\audit-vpx-tables-output.txt' `
| ConvertFrom-Csv -Delimiter ';' -Header 'Method','TablePath','Message'
$output `
| Where-Object Method -notin 'Texture::GetRawBitmap', 'DynamicDispatch::GetIDsOfNames', 'PinMAME:PinMAME::OnLogMessage' `
| Select-Object @{Name='Name';Expression={Split-Path -Leaf $_.TablePath}},Message `
#>
[CmdletBinding()]
Param(
    [string]$VpxVersion = '10.9',
    [string]$VpxExePath = '.\VPinballX_BGFX64.exe',
    # e.g. "tables\Lost World (Bally 1978)"
    [string]$TablePath = '.\tables',
    [switch]$AuditOnly
)

$logFilename = "$env:AppData\VPinballX\$VpxVersion\vpinball.log"

$tableFiles = Get-ChildItem -LiteralPath $TablePath -Filter '*.vpx' -Recurse
$tablesCount = $tableFiles.Count

if ($tablesCount -eq 0) {
    Write-Warning "No tables found in '$TablePath'"
    return
}

Write-Verbose "Starting table audit for $tablesCount tables"
for ($tableIndex = 0; $tableIndex -lt $tablesCount; $tableIndex++) {
    $tableFile = $tableFiles[$tableIndex]

    $tableBaseName = $tableFile.BaseName
    $tableFullName = $tableFile.FullName

    Write-Verbose "Processing table ""$tableFullName"""

    Write-Progress `
        -Activity "Checking Tables ($($tableIndex + 1)/$tablesCount)" `
        -Status $tableBaseName `
        -PercentComplete (($tableIndex / $tablesCount) * 100)

    # Run the table with VPinballX_BGFX64.exe in the quickest manner to capture log info.

    # Before running a table, reset log.
    Remove-Item -LiteralPath $logFilename -ErrorAction SilentlyContinue

    #-CaptureAttract spec.json runs a capture described by a JSON file (comments allowed).

    # $proc = Start-Process -Wait -WindowStyle Minimized -FilePath $VpxExePath -ArgumentList '-CaptureAttract', $specFile | Out-Null
    $ProcessInfo = New-Object Diagnostics.ProcessStartInfo
    $ProcessInfo.FileName = $VpxExePath
    if ($AuditOnly) {
        $specFile = $null
        $displayFile = $null

        # Audit mode is much faster, but doesn't check for pinmame rom issues.
        $ProcessInfo.Arguments = "-Audit ""$tableFullName"""
    }
    else {
        $specFile = "$env:TEMP/_.json" -replace '\\', '/'
        $displayFile = "$env:TEMP/_.webp" -replace '\\', '/'

        @{
            version            = 1
            table              = $tableFullName -replace '\\', '/'
            mode               = 'still'
            startupWaitSeconds = 0
            playfieldViewMode  = 'cabinet'
            video              = @{}
            displays           = @(
                @{
                    id   = 'backglass'
                    file = $displayFile
                }
            )
        } | ConvertTo-Json -Compress | Set-Content -LiteralPath $specFile

        $ProcessInfo.Arguments = "-CaptureAttract $specFile"
    }
    $ProcessInfo.RedirectStandardError = $true
    $ProcessInfo.RedirectStandardOutput = $true
    $ProcessInfo.UseShellExecute = $false
    $ProcessInfo.WindowStyle = [Diagnostics.ProcessWindowStyle]::Minimized
    $Process = New-Object System.Diagnostics.Process
    $Process.StartInfo = $ProcessInfo

    Write-Verbose "Running $($ProcessInfo.FileName) $($ProcessInfo.Arguments)"

    $Process.Start() | Out-Null
    $Process.StandardOutput.ReadToEnd() | Out-Null
    $Process.WaitForExit()
    $exitCode = $Process.ExitCode

    if (-not $AuditOnly) {
        Remove-Item -LiteralPath $specFile -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $displayFile -ErrorAction SilentlyContinue
    }

    if ($exitCode -ne 0) {
        "Process start failed;$tableBaseName;Exit Code $exitCode"
    }
    Write-Verbose "Finished running table $tableBaseName"

    # After running the table, read the log to parse any errors or messages
    $log = Get-Content $logFilename -ErrorAction Stop

    # Regex pattern to parse log file lines.
    $regex = '^(?<date>\d{4}-\d{2}-\d{2})\s+(?<time>\d{2}:\d{2}:\d{2})\.(?<milliseconds>\d{3})\s+(?<level>[A-Z]+)\s+\[(?<thread_id>.+)\]\s+\[(?<function>.+)@(?<line_number>\d+)\]\s+(?<message>.+)$'

    $currentFilePath = $null
    $inOnLogMessage = $false
    $logMessage = ""
    $messageShown = $false

    for ($i = 0; $i -lt $log.Length; $i++) {
        $line = $log[$i]

        if ($line -notmatch $regex) {
            if ($inOnLogMessage) {
                $logMessage += "$line,"
            }
            continue
        }

        $function = $Matches['function']
        $message = $Matches['message']

        # 2026-12-15 12:26:57.364 INFO  [29360] [PinTable::LoadGameFromFilename@1476] LoadGameFromFilename E:\Visual Pinball\tables\America 1492 (Juegos Populares 1986)\America 1492 (Juegos Populares 1986) Javito 2.0.vpx
        if ($function -eq 'PinTable::LoadGameFromFilename') {
            # Start of game load

            if ($message -like 'LoadGameFromFileName *') {
                $currentFilePath = $message.SubString(21)
            }
        }
        elseif ($Matches['level'] -eq 'ERROR') {
            if ($function -eq 'PinMAME:PinMAME::OnLogMessage') {
                # PinMAME log message - grab text within two ERROR messages.
                #
                # 2026-12-16 10:10:05.287 ERROR [16656] [PinMAME:PinMAME::OnLogMessage@260] display_rom_load_results():
                # lluck1.bin   NOT FOUND
                # lluck2.bin   NOT FOUND
                # ERROR: required files are missing, the game cannot be run.
                # 2026-12-16 10:10:05.362 ERROR [20956] [PinMAME:PinMAME::Controller::Run@316] Failed to start emulation of rom 'vegast'

                $inOnLogMessage = $true
            }
            else {
                if ($inOnLogMessage) {
                    # Log message complete.
                    "PinMAME:PinMAME::OnLogMessage;$currentFilePath;$logMessage"
                    $inOnLogMessage = $false
                    $logMessage = ""
                }

                "$function;$currentFilePath;$message"
                $messageShown = $true
            }
        }
    }
    if (-not $messageShown) {
        Write-Host -ForegroundColor Green "'$currentFilePath' GOOD"
    }
    else {
        Write-Host -ForegroundColor Red "'$currentFilePath' BAD"
    }
}
