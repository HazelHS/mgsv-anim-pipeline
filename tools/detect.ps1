# Prints default answers for the .bat prompts as KEY=VALUE lines.
# Order: last run's answers (settings.txt) -> auto-detection -> empty.
param([string]$PkgRoot)
$ErrorActionPreference = "SilentlyContinue"
$settings = @{}
$sf = Join-Path $PkgRoot "settings.txt"
if (Test-Path $sf) { Get-Content $sf | ForEach-Object { if ($_ -match '^(\w+)=(.*)$') { $settings[$Matches[1]] = $Matches[2] } } }

function Get-Game {
    if ($settings.GAME -and (Test-Path $settings.GAME)) { return $settings.GAME }
    $libs = @()
    $steam = (Get-ItemProperty "HKCU:\Software\Valve\Steam").SteamPath
    if ($steam) {
        $libs += $steam
        $vdf = Join-Path $steam "steamapps\libraryfolders.vdf"
        if (Test-Path $vdf) { Select-String -Path $vdf -Pattern '"path"\s+"([^"]+)"' | ForEach-Object { $libs += ($_.Matches[0].Groups[1].Value -replace '\\\\', '\') } }
    }
    $libs += "C:\Program Files (x86)\Steam"
    foreach ($l in $libs) {
        $g = Join-Path $l "steamapps\common\MGS_TPP"
        if (Test-Path (Join-Path $g "master\chunk0.dat")) { return $g }
    }
    return ""
}
function Get-Fox {
    if ($settings.FOX -and (Test-Path (Join-Path $settings.FOX "FoxBrowser.exe"))) { return $settings.FOX }
    $parent = Split-Path -Parent $PkgRoot
    foreach ($d in @($PkgRoot, $parent)) {
        $hit = Get-ChildItem $d -Filter FoxBrowser.exe -Recurse -Depth 2 | Select-Object -First 1
        if ($hit) { return $hit.DirectoryName }
    }
    return ""
}
function Get-Blender {
    if ($settings.BLENDER -and (Test-Path $settings.BLENDER)) { return $settings.BLENDER }
    $hit = Get-ChildItem "C:\Program Files\Blender Foundation" -Filter blender.exe -Recurse -Depth 1 |
           Sort-Object { [version](($_.Directory.Name -replace '[^0-9.]', '') + '.0') } -Descending | Select-Object -First 1
    if ($hit) { return $hit.FullName }
    return ""
}
$out = $settings.OUT
if (-not $out) { $out = Join-Path ([Environment]::GetFolderPath("MyDocuments")) "MGSV_Animations" }
"GAME=$(Get-Game)"
"OUT=$out"
"FOX=$(Get-Fox)"
"BLENDER=$(Get-Blender)"
