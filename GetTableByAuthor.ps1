Param(
    [string]$Author = 'jpsalas',
    [string]$DatabasePath = '.\pinballxdatabase.csv'
)

Import-Csv `
    -LiteralPath $DatabasePath `
    -ErrorAction Stop `
| Where-Object {
    ($_.'Table Author(s)' -split ', ') -contains $Author } `
| Select-Object -ExpandProperty 'Table Name (Manufacturer Year)'
