Param(
    [string]$TablePath = './tables'
)

# {
# 	"Info": {
# 		"Title": "...",                    <= Display title
# 		"Description": "...",              <= Additional short description
# 		"Authors": ["xxx", "yyy"],         <= List of the authors
# 		"Manufacturer": "...",             <= Reference to the manufacturer of the real table that inspired this file, or name that the authors chose to 'brand' themselves
# 		"Year": 2026,                      <= Year of production of the first real table that inspired this file, or year of first sharing of this file
# 		"VPSId": "...",                    <= [Virtual Pinball Datasheet](https://github.com/xantari/VPS.Database/) Id if this file is referenced in this database
# 		"IPDBId": "...",                   <= [IPDB](https://www.ipdb.org/) Id, which gives a reference to a real table that this virtual table is linked to (recreation, inspired by, ...)
# 	},
# 	"User": {
# 		"Rating": 8,                       <= number between 0 (unrated) to 10
# 		"Favorite": 0,                     <= flag between '1' and '0'
# 		"LastRun": "2023-11-18T23:00:00Z", <= date of last start or undefined
# 		"StartCount": 58,                  <= number of start
# 		"RunTime": 11530,                  <= cumulated duration of running (seconds)
# 		"Tags": ["xx", "yy"]               <= list of user defined tags
# 	},
# 	"VPX": {
# 		"Version": "1.2",                  <= version of the table file that was last played
# 		"LastRun": "2023-11-18T23:00:00Z", <= date of last game start
# 		"RunCount": 58,                    <= number of game starts
# 		"RunTime": 11530                   <= cumulated duration of play (seconds)
# 	}
# }

# NOTE: PUPlookup doesn't have "Table Name (Manufacturer Year)" column e.g. "1-2-3 (Automaticos 1973) JPSalas 7.0"
# Need to export file exported from https://virtualpinballspreadsheet.github.io/ instead.
$pinballxdatabase = './pinballxdatabase.csv'

Write-Host "* Loading VPS data from '$pinballxdatabase'"
$csv = Get-Content -LiteralPath $pinballxdatabase -ErrorAction Stop | ConvertFrom-Csv

Write-Host "* Scanning tables in '$TablePath'"
$tables = Get-ChildItem -Recurse -File -Include '*.vpx' $TablePath
$tablesCount = $tables.Count
$tableIndex = 0

foreach ($table in $tables) {
    $basename = $table.BaseName
    $directory = $table.Directory
    $leaf = Split-Path $table.Directory -Leaf

    Write-Progress `
        -Activity "Checking Media ($($tableIndex + 1)/$tablesCount)" `
        -status $basename `
        -PercentComplete (($tableIndex / $tablesCount) * 100)
    $tableIndex++

    $matchingCsv = $csv | Where-Object { $_.'Table Name (Manufacturer Year)' -eq $basename }
    if (-not $matchingCsv) {
        Write-Host -ForegroundColor Yellow "No matching CSV entry found for '$basename'"
        continue
    }

    $infoFile = "$directory\$($leaf).info"
    if (Test-Path $infoFile) {
        Write-Host -ForegroundColor Yellow "Info file already exists for '$basename'. Skipping."
        continue
    }

    $info = @{
        Info = @{
            IPDBId = $matchingCsv.'IPDB Number'
            Title = ($matchingCsv.'Table Name (Manufacturer Year)' -split ' \(')[0]
            Manufacturer = $matchingCsv.'Manufacturer'
            Year = $matchingCsv.'Year'
            Type = $matchingCsv.'Type'
            Themes = @($matchingCsv.'Theme' -split ', ')
            # VPSId = "HBj7RE1v"
        }
    }

    $info | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $infoFile
}

