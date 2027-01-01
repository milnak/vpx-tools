# Code loosely based on https://github.com/evilwraith/vpinfe/blob/master/common/vpsdb.py
[CmdletBinding()]
Param(
    [string]$TableFolder = '.\tables',
    [switch]$UseVpsDB
)

# Virtual Pinball Spreadsheet: https://virtualpinballspreadsheet.github.io

# MediaDB: https://github.com/superhac/vpinmediadb

# Map from VPS ID to resource URLs.
# $vpinmdbUrl = 'https://raw.githubusercontent.com/superhac/vpinmediadb/refs/heads/main/vpinmdb.json'
$vpinmdbUrl = 'https://github.com/superhac/vpinmediadb/raw/refs/heads/main/vpinmdb.json'

# Local VPS file cache
$vpsdbPath = './vpsdb.json'
$vpspuplookuppath = './puplookup.csv'

# -----------------------------------------------------------------------------
# Table lookups

<#
Fuzzy search for a table by name, manufacturer, and year.
#>
function LookupName {
    [CmdletBinding()]
    param (
        [object]$VpsdbData,
        [string]$Name,
        [string]$Manufacturer,
        [int]$Year
    )

    Write-Verbose "Looking up table: Name='$Name', Manufacturer='$Manufacturer', Year='$Year'"

    if (-not ($Name -and $Manufacturer -and $Year)) {
        return $null
    }

    foreach ($table in $VpsdbData) {
        if ($Name.ToLower() -ne $table.name.ToLower()) {
            continue
        }

        if ($Manufacturer.ToLower() -ne $table.manufacturer.ToLower()) {
            continue
        }

        if ($Year -ne $table.year) {
            continue
        }

        return $table
    }

    return $null
}

<#
Parses a directory name of format: 'Name (Manufacturer Year)'
and ignores any suffix text after that block.
#>
function ParseTableNameFromDir {
    param (
        [string]$DirectoryName
    )

    # Example: 'Attack From Mars (Bally 1995) (v2)'
    $pattern = '^(.+?) \(([^()]+) (\d{4})\)(?:\s.*)?$'
    $match = [regex]::Match($DirectoryName, $pattern)
    if (-not $match.Success) {
        return $null
    }

    $name = $match.Groups[1].Value
    # e.g. "Addams Family, The" -> "The Addams Family"
    if ($name -like '*, The') {
        $name = "The " + $name -replace ', The$'
    }

    $manufacturer = $match.Groups[2].Value

    $year = [int]$match.Groups[3].Value

    return @{
        Name         = $name
        Manufacturer = $manufacturer
        Year         = $year
    }
}

# -----------------------------------------------------------------------------
# Remote content handling

function DownloadMediaJson {
    try {
        Invoke-RestMethod -Uri $vpinmdbUrl
    }
    catch {
        Write-Error "Failed to retrieve vpinmdb.json: $_"
        return $null
    }
}

<#
Downloads a single media file by URL.
#>
function DownloadMediaFile {
    param (
        [string]$Url,
        [string]$Filename
    )

    Write-Verbose "Downloading '$Filename' from '$Url'"
    try {
        Invoke-WebRequest -Uri $Url -OutFile $Filename

        $leaf = Split-Path -Leaf $Filename
        Write-Host "  [Downloaded] $leaf"
    }
    catch {
        Write-Warning "  [Failed] '$Filename' from '$Url': $_"
    }
}

# -----------------------------------------------------------------------------
# Local file helpers

function DownloadMediaForTable {
    param (
        # VPS media database JSON object for TableID
        [object]$TableMediaJson,
        # Local directory where the table files are stored, e.g.
        # "E:\Visual Pinball\tables\'300' (Gottlieb 1975)"
        [string]$TableDirectoryName,
        # VPS ID, e.g. "H2bL8wJ-"
        [string]$vpsDbId,
        # Name (Manufacturer Year), e.g. "'300' (Gottlieb 1975)"
        [string]$TableFullName
    )

    function DownloadMedia {
        param (
            # Media info object from vpinmediadb/
            # e.g. @{bg=...; bg_md5=...; table=...; table_md5=...; table_video=...; table_video_md5=...}
            [object]$Metadata,
            # Which asset, e.g. "bg"
            [string]$Key,
            # Local path, e.g.
            # E:\Visual Pinball\tables\'300' (Gottlieb 1975)/medias/bg.png
            [string]$Filename
        )

        $mediaUrl = $Metadata.$Key

        if (-not $mediaUrl) {
            Write-Host "  [Unavailable] $(Split-Path -Leaf $Filename)"
            return $null
        }

        # NOTE: Last-Modified header isn't returned for this content.  There is an ETAG, however.

        # If local file exists, check it against the remote MD5 hash.
        if (Test-Path -LiteralPath $Filename) {
            $remoteMd5 = $Metadata."${Key}_md5"
            $localMd5 = Get-FileHash -Path $Filename -Algorithm MD5 | Select-Object -ExpandProperty Hash
            # Write-Host "Local MD5 for $($Filename): $localMd5"
            if ($localMd5.ToLower() -eq $remoteMd5.ToLower()) {
                # Write-Host "  [Up to date] $(Split-Path -Leaf $Filename)"
                return
            }

            Write-Verbose "MD5 mismatch for $Filename, downloading new version."
        }

        DownloadMediaFile -Url $mediaUrl -Filename $Filename
    }

    # Ensure medias directory exists
    $mediasDir = Join-Path $TableDirectoryName 'medias'
    if (-not (Test-Path -Path $mediasDir)) {
        New-Item -ItemType Directory -Path $mediasDir -ErrorAction SilentlyContinue | Out-Null
    }

    # VPX front end folder info:
    # https://github.com/vpinball/vpinball/blob/master/docs/Frontend.md
    # https://github.com/vpinball/vpinball/blob/master/docs/FileLayout.md

    # TODO: Determine correct filename prefix and extension for media

    # e.g.
    #   "025ojqP4": {
    #     "1k": {
    #       "bg": "<URL>",
    #       "bg_md5": "740e56de50529e2b1e15a51b0c270e64",
    #       "dmd": "<URL>",
    #       "dmd_md5": "02cb0d669052292c7070b2d954b67a4b",
    #       "table": "<URL>",
    #       "table_md5": "91cf9a51a3ff857026126ef002d3247a",
    #       "fss": "<URL>",
    #       "fss_md5": "8ac63ef05374a5e29a7667894ef4a674",
    #       "table_video": "<URL>",
    #       "table_video_md5": "231640e18e0aa7944e95c6bfb025e80f"
    #       "dmd_video": "<URL>",
    #       "dmd_video_md5": "33ab6f6d9553c74c2a1404bb863bf1c5"
    #     },
    #     "4k": {
    #     },
    #     "wheel": "<URL>",
    #     "wheel_md5": "68c0ff9cd85bc5dd08e737bb987bca0f",
    #     "cab": "<URL>",
    #     "cab_md5": "db1af4cc4478c3df0e744ef48d21ba44",
    #     "flyer": "<URL>",
    #     "flyer_md5": "c7dbd8dd32b59fca9b3199b9cc6afcc6",
    #     "realdmd": "<URL>",
    #     "realdmd_md5": "00acc86bcf9c2ad73afa4a924f4367e3",
    #     "realdmd_color": "<URL>",
    #     "realdmd_color_md5": "9c61fc10708a3e6eda8e987e9123d49a",
    #     "audio": "<URL>",
    #     "audio_md5": "c71664dfda99c81978ac2f9ee5cbbaba",
    #     "version": "8c0d8acc3f4b756d99e990c457c41eab"
    #   },

    # Within '1k' key

    DownloadMedia `
        -Metadata $tableMediaJson.'1k' `
        -Key 'bg' `
        -FileName (Join-Path $mediasDir "(Backglass) $TableFullName.png")

    # DownloadMedia `
    #     -Metadata $tableMediaJson.'1k' `
    #     -Key 'dmd' `
    #     -FileName (Join-Path $mediasDir "(RealDMD) $TableFullName.png")

    DownloadMedia `
        -Metadata $tableMediaJson.'1k' `
        -Key 'table_video' `
        -FileName (Join-Path $mediasDir "(Playfield) $TableFullName.mp4")

    # DownloadMedia `
    #     -Metadata $tableMediaJson.'1k' `
    #     -Key 'dmd_video' `
    #     -FileName (Join-Path $mediasDir "(DMD-Video) $TableFullName.mp4")

    # Other assets

    DownloadMedia `
        -Metadata $tableMediaJson `
        -Key 'wheel' `
        -FileName (Join-Path $mediasDir "(Wheel) $TableFullName.png")

    # DownloadMedia `
    #     -Metadata $tableMediaJson `
    #     -Key 'cab' `
    #     -FileName (Join-Path $mediasDir "(Cab) $TableFullName.png")

    DownloadMedia `
        -Metadata $tableMediaJson `
        -Key 'flyer' `
        -FileName (Join-Path $mediasDir "(GameInfo) $TableFullName.png")

    DownloadMedia `
        -Metadata $tableMediaJson `
        -Key 'realdmd' `
        -FileName (Join-Path $mediasDir "(RealDMD) $TableFullName.png")

    DownloadMedia `
        -Metadata $tableMediaJson `
        -Key 'realdmd_color' `
        -FileName (Join-Path $mediasDir "(RealColorDMD) $TableFullName.png")

    DownloadMedia `
        -Metadata $tableMediaJson `
        -Key 'audio' `
        -FileName (Join-Path $mediasDir "(Audio) $TableFullName.mp3")
}

function Get-VpsDb {
    [CmdletBinding()]
    param(
        [string]$VpsdbPath,
        [string]$VpsPupLookupPath
    )

    # Virtual Pinball Spreadsheet (VPS) database JSON URL
    $vpsUrlLastUpdateUrl = 'https://raw.githubusercontent.com/VirtualPinballSpreadsheet/vps-db/refs/heads/main/lastUpdated.json'
    $vpsdbLastUpdatedFile = "$env:TEMP\VpsDbVersion.txt"
    # $VpsDbUrl = 'https://github.com/VirtualPinballSpreadsheet/vps-db/raw/refs/heads/main/db/vpsdb.json'
    $VpsDbUrl = 'https://virtualpinballspreadsheet.github.io/vps-db/db/vpsdb.json'
    $VpsPupLookupUrl = 'https://virtualpinballspreadsheet.github.io/vps-db/db/puplookup.csv'
    # Fetch the last update version string from VPSdb.
    $remoteVpsDbVersion = $null
    try {
        $remoteVpsDbVersion = Invoke-RestMethod -Uri $vpsUrlLastUpdateUrl
        Write-Verbose "Remote VPSdb version @ VPSdb: $remoteVpsDbVersion"
    }
    catch {
        throw "Failed to download remote VpsDb version: $_"
    }

    $localVpsDbVersion = Get-Content -Path $VpsdbLastUpdatedFile -ErrorAction SilentlyContinue

    # Download files only if newer on server
    if ($localVpsDbVersion -ne $remoteVpsDbVersion) {
        Write-Verbose "Local VPSdb version $localVpsDbVersion"

        Write-Host "Updating $VpsdbPath $localVpsDbVersion -> $remoteVpsDbVersion"
        $content = Invoke-RestMethod -Uri $VpsDbUrl
        $content | ConvertTo-Json -Depth 5 | Set-Content -Path $VpsdbPath -Encoding UTF8

        Write-Host "Downloading latest $VpsPupLookupPath ($remoteVpsDbVersion)"
        $content = Invoke-RestMethod -Uri $VpsPupLookupUrl
        $content | Set-Content -Path $VpsPupLookupPath -Encoding UTF8

        # Update the local VPSdb version
        Set-Content -Path $VpsdbLastUpdatedFile -Value $remoteVpsDbVersion
    }

    if (Test-Path -Path $VpsdbPath) {
        try {
            $vpsdbData = Get-Content -Path $VpsdbPath -Raw | ConvertFrom-Json
            Write-Verbose "Total VPSdb entries: $($vpsdbData.Count)"
        }
        catch {
            throw "Invalid JSON format in $($VpsdbPath): $_"
        }
    }
    else {
        throw "JSON file $VpsdbPath not found. Try deleting $VpsdbLastUpdatedFile and retrying."
    }
}

function Write-MediaUrls {
    param (
        [string]$Label,
        [object[]]$Urls
    )

    $availableUrls = @($Urls | Where-Object { $_ } | Select-Object -Unique)
    Write-Host "  ${Label}:"
    if ($availableUrls.Count -eq 0) {
        Write-Host "    (none available)"
        return
    }

    foreach ($url in $availableUrls) {
        Write-Host "    $url"
    }
}

###############################################################
# MAIN

Write-Verbose "Initializing VPSdb"
Get-VpsDb -VpsdbPath $vpsdbPath -VpsPupLookupPath $vpspuplookuppath

$vpsdbData = Get-Content -Path $vpsdbPath -Raw -errorAction Stop | ConvertFrom-Json

####

Write-Verbose "Reading VPX tables from $TableFolder"
$tableFiles = @(Get-ChildItem -File -Include '*.vpx' -Path $TableFolder -Recurse)
$tablesCount = $tableFiles.Count

if ($tablesCount -eq 0) {
    Write-Warning "No VPX tables found in '$TableFolder'."
    return
}

$mediaSource = if ($UseVpsDB) { 'VPSdb (links only)' } else { 'VPinMedia (downloads)' }
Write-Host "Checking $tablesCount table(s) in '$TableFolder'"
Write-Host "Media source: $mediaSource"

if (-not $UseVpsDB) {
    $vpinmediadbjson = DownloadMediaJson
}

for ($tableIndex = 0; $tableIndex -lt $tablesCount; $tableIndex++) {
    $tableFile = $tableFiles[$tableIndex]

    $tableBaseName = $tableFile.BaseName

    Write-Host ""
    Write-Host "[$($tableIndex + 1)/$tablesCount] $tableBaseName"
    Write-Progress `
        -Activity "Checking media" `
        -Status $tableBaseName `
        -PercentComplete (($tableIndex / $tablesCount) * 100)

    $tableInfo = ParseTableNameFromDir -DirectoryName $tableBaseName

    # Lookup the table in the VPSDB to get its ID

    $lookupResult = LookupName `
        -VpsdbData $vpsdbData `
        -Name $tableInfo.name `
        -Manufacturer $tableInfo.manufacturer `
        -Year $tableInfo.year
    if (-not $lookupResult) {
        Write-Warning "No VpsDB match found for '$tableBaseName'. Can't determine VPSDB ID."
        continue
    }

    $vpsDbId = $lookupResult.id

    $tableFullName = "$($tableInfo.name) ($($tableInfo.manufacturer) $($tableInfo.year))"

    if (-not $UseVpsDB) {
        $tableMediaJson = $vpinmediadbjson.$($lookupResult.id)
        if ($tableMediaJson) {
            Write-Verbose "vpinmedia JSON for table: $($tableFullName) [$vpsDbId]: $($tableMediaJson | ConvertTo-Json -Compress)"

            DownloadMediaForTable `
                -TableMediaJson $tableMediaJson `
                -TableDirectoryName $tableFile.DirectoryName `
                -VpsDbId $vpsDbId `
                -TableFullName $tableFullName
        }
        else {
            Write-Warning "No VPinMedia entry found for '$tableFullName' [$vpsDbId]."
        }
    }

    # if ($UseVpsDB) {
    #     $json = $vpsdbData | Where-Object { $_.id -eq $vpsDbId }
    #     if ($json) {
    #         # $mediaFolder = Join-Path -Path $tableFile.DirectoryName -ChildPath 'medias'

    #         $file = "$mediaFolder\(Playfield) $tableFullName"

    #         if ((Get-ChildItem -File "$File\*").Count -eq 0) {
    #             Write-MediaUrls -Label 'Table images' -Urls @(
    #                 $json.tableFiles | Where-Object tableFormat -eq 'VPX' | ForEach-Object { $_.imgUrl }
    #             )
    #         }

    #         $file = "$($tableFile.DirectoryName)\(Playfield) $tableFullName.directb2s"
    #         if (-not (Test-Path -PathType Leaf -Path $file)) {
    #             Write-MediaUrls -Label 'B2S files' -Urls @(
    #                 $json.b2sFiles | ForEach-Object { $_.urls } | ForEach-Object { $_.url }
    #             )
    #         }

    #         Write-MediaUrls -Label 'Wheel art files' -Urls @(
    #             $json.wheelArtFiles | ForEach-Object { $_.urls } | ForEach-Object { $_.url }
    #         )
    #         Write-MediaUrls -Label 'Topper files' -Urls @(
    #             $json.topperFiles | ForEach-Object { $_.urls } | ForEach-Object { $_.url }
    #         )
    #     }
    #     else {
    #         Write-Warning "No VpsDB entry found for '$tableFullName' [$vpsDbId]."
    #     }

    #     Start-Sleep 5
    # }
}

Write-Progress -Activity "Checking media" -Completed
