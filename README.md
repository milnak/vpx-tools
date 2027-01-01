# vpx-tools

## GetVPinballXMedia.ps1

Download table media, or list available VPSdb media links without downloading:

```powershell
.\GetVPinballXMedia.ps1 -TableFolder 'E:\Visual Pinball\tables'
.\GetVPinballXMedia.ps1 -TableFolder 'E:\Visual Pinball\tables' -UseVpsDB
```

Console output groups media by table, labels downloads, up-to-date files, and
unavailable assets, and ends with table match totals. VPSdb mode lists one URL
per line and marks empty categories. Use `-Verbose` for diagnostic details.
