[CmdletBinding()]
Param(
    [string]$TablePath = 'tables'
)

# NOTE: PUPlookup doesn't have "Table Name (Manufacturer Year)" column e.g. "1-2-3 (Automaticos 1973) JPSalas 7.0"
# Need to export file exported from https://virtualpinballspreadsheet.github.io/ instead.
$pinballxdatabase = './pinballxdatabase.csv'

Write-Host "* Loading VPS data from '$pinballxdatabase'"
$csv = Get-Content -LiteralPath $pinballxdatabase -ErrorAction Stop | ConvertFrom-Csv

Write-Host "* Scanning tables in '$TablePath'"
$tables = Get-ChildItem -Recurse -File -Include '*.vpx' $TablePath

$tablesCount = $tables.Count
if ($tablesCount -eq 0) {
    Write-Warning "No tables found in '$TablePath'"
    return
}

$tableIndex = 0

$header = "Report for '$(Resolve-Path $TablePath)'"
$header
'-' * $header.Length

$outOfDate = 0

foreach ($table in $tables) {
    # E.G. Taxi (Williams 1988) 32assassin 2.0
    $basename = $table.BaseName

    # 'Scared Stiff (Bally 1996) VPW v1.1.1'
    if (-not ($basename -match '^(?<Name>.*)\s+\((?<Manufacturer>[^()]+)\s+(?<Year>\d{4})\)\s+(?<Author>\S+)\s+(?<Version>(.+))$')) {
        Write-Warning "Cant parse '$basename'. Check PinballX database for the correct format."
        continue
    }

    # e.g. "Godzilla (Sega 1998) VPW 1.3 MOD VR"
    # Name: Godzilla
    # Manufacturer: Sega
    # Year: 1998
    # Author: VPW
    # Version: 1.3 MOD VR
    $vpsTableName = ('{0} ({1} {2}) {3}' -f $matches['Name'], $matches['Manufacturer'], $matches['Year'], $matches['Author'])

    # Versions aren't always in a standard format (e.g.), so we need to handle exceptions
    try {
        $version = ([Version]$matches['Version']).ToString()
    }
    catch {
        $version = $matches['Version']
    }

    Write-Progress `
        -Activity "Checking Media ($($tableIndex + 1)/$tablesCount)" `
        -status $basename `
        -PercentComplete (($tableIndex / $tablesCount) * 100)
    $tableIndex++

    Write-Verbose "Looking up table '$VpsTableName' in VPS lookup CSV"
    $results = $csv | Where-Object { $_.'Table Name (Manufacturer Year)' -like "$($VpsTableName)*" }
    if ($results.Count -eq 0) {
        Write-Warning "No results for '$basename'"
        continue
    }

    # Versions aren't always in a standard format (e.g.), so we need to handle exceptions,
    # but if it is, normalize it so that "1.0.0" matches "1.0"
    try {
        $tableVersion = ([Version]$results.'Table Version').ToString()
    }
    catch {
        $tableVersion = $matches['Version']
    }

    $results = $results | Where-Object { $tableVersion -ne $version }
    if ($results.Count -eq 0) {
        # Up to date
        continue
    }
    if ($results.Count -gt 1) {
        Write-Warning "Multiple results found for '$basename'"
    }
    else {
        if ($results.'Table Name (Manufacturer Year)' -ne $basename) {
            $ipdbNumber = $results.'IPDB Number'
            $tableVersion = $results.'Table Version'
            $version = $matches['Version']
            "$VpsTableName (IPDB $ipdbNumber): $version -> $tableVersion"
            if (Test-Path -PathType Leaf '.\puplookup.csv') {
                # Find the download URL
                $puplookupResult = Import-Csv '.\puplookup.csv' | Where-Object { $_.IPDBNum -eq $ipdbNumber -and $_.GAMEVER -eq $tableVersion }
                if ($puplookupResult.Count -eq 1 -and $puplookupResult.WebLink2URL) {
                    "  URL: $($puplookupResult.WebLink2URL)"
                }
            }
            ++$outOfDate
        }
    }
}

Write-Host "* Out of date tables: $outOfDate / $tablesCount"
