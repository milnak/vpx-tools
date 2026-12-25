[CmdletBinding()]
Param([string]$VpxExePath = '.')

function Get-GithubUpdate {
    param (
        [Parameter(Mandatory)][string]$VpxExePath,
        [Parameter(Mandatory)][string]$Repo
    )

    Write-Host "Checking $Repo for updates..."

    $vpxItem = Get-Item -LiteralPath $VpxExePath -ErrorAction SilentlyContinue
    if ($vpxItem) {
        # e.g. "3.7.0.222.8133307"
        $localVersion = $vpxItem.VersionInfo.ProductVersion # -replace '\.\d+$',''
    }
    else {
        Write-Warning "'$VpxExePath' not found. Assuming new install."
        $localVersion = '0.0.0.0'
    }

    try {
        # Note: /releases/latest doesn't include pre-release versions.
        $json = (Invoke-WebRequest -Uri ('https://api.github.com/repos/{0}/releases' -f $Repo)).Content | ConvertFrom-Json
    }
    catch {
        Write-Warning "Failed to check $Repo : $_"
        return $null
    }

    #  e.g. "v10.8.0-2051-28dd6c3"
    $onlineVersion = @($json.tag_name)[0] -replace '^v', ''

    @{
        OnlineVersion = $onlineVersion
        LocalVersion  = $localVersion
        Path          = $VpxExePath
        Assets        = $json.assets.browser_download_url
    }
}

function Show-UpdateResult {
    param (
        [Parameter(Mandatory)][string]$Label,
        [Parameter(Mandatory)][hashtable]$Result,
        [Parameter(Mandatory)][string]$ExtractPath,
        [Parameter(Mandatory)][scriptblock]$AssetFilter
    )

    $localVersion = $Result.LocalVersion -replace '-', '.'
    $onlineVersion = $Result.OnlineVersion -replace '-', '.'

    Write-Host -ForegroundColor Cyan "${Label}:"
    'Local version:  {0} ({1})' -f $localVersion, $Result.Path
    'Online version: {0}' -f $onlineVersion

    Write-Verbose "Comparing local version '$localVersion' with online version '$onlineVersion'."
    Write-Verbose "Local version: '$localVersion'"
    Write-Verbose "Online version: '$onlineVersion'"
    Write-Verbose "Extract path: '$ExtractPath'"
    Write-Verbose "Asset filter: '$AssetFilter'"
    Write-Verbose "Assets: '$($Result.Assets | Out-String)'"

    if ($localVersion -lt $onlineVersion) {
        Write-Host -ForegroundColor Yellow "$Label update available (Extract to '$ExtractPath', overwriting existing files):"
        $Result.Assets | Where-Object { $_ -like "*$($Result.OnlineVersion)*" } | Where-Object $AssetFilter
    }
    else {
        Write-Host -ForegroundColor Green 'Latest version installed.'
    }
    ''
}

### Visual Pinball X

$destination = Resolve-Path -LiteralPath $VpxExePath
$result = Get-GithubUpdate  `
    -VpxExePath (Join-Path -Path $destination -ChildPath 'VPinballX_BGFX64.exe') `
    -Repo 'vpinball/vpinball'
if ($result) {
    # 10.9: For Windows, use the standard build
    # e.g. /releases/download/v10.9.0-7447-53174468b/VPinballX-10.9.0-7447-53174468b-windows-x64-Release.zip
    Show-UpdateResult `
        -Label 'Visual Pinball X' `
        -Result $result -ExtractPath $destination `
        -AssetFilter { $_ -like '*/VPinballX-10.*-windows-x64-Release.zip' }
}

# As of 2026-12-08, VPX standalone no longer needs a separate VPinMAME or dmd-extensions download.

### Visual PinMAME

# $vpinmame_path = Join-Path -Path $VpxExePath -ChildPath 'VPinMAME'
# New-Item -Path $vpinmame_path -ItemType Directory -ErrorAction SilentlyContinue | Out-Null
# New-Item -Path (Join-Path -Path $vpinmame_path -ChildPath 'roms') -ItemType Directory -ErrorAction SilentlyContinue | Out-Null
# $vpinmame_path = Resolve-Path -LiteralPath $vpinmame_path

# $result = Get-GithubUpdate -Path (Join-Path -Path $vpinmame_path -ChildPath 'VPinMAME64.dll') -Repo 'vpinball/pinmame'
# if ($result) {
#     Show-UpdateResult `
#         -Label 'Visual PinMAME' `
#         -Result $result -ExtractPath $vpinmame_path `
#         -AssetFilter { $_ -like '*/VPinMAME-sc-*-win-x64.zip' }
# }

### dmd-extensions

# $result = Get-GithubUpdate -Path (Join-Path -Path $vpinmame_path -ChildPath 'dmdext.exe') -Repo 'freezy/dmd-extensions'
# if ($result) {
#     Show-UpdateResult `
#         -Label 'dmd-extensions' `
#         -Result $result -ExtractPath $vpinmame_path `
#         -AssetFilter { $_ -like '*/dmdext-v*-x64.zip' }
# }
