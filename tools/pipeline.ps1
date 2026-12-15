<#
  MGSV: The Phantom Pain - player animation -> animation-only GLB pipeline.
  Normally started by Run_MGSV_Anim_Pipeline.bat. See README.md.

  Steps:
    1. Check requirements (game, FoxBrowser, Blender, .NET 10 runtime).
    2. Unpack FoxBrowser's own libraries from FoxBrowser.exe into a work folder (nothing of FoxBrowser ships in this package).
    3. Use FoxBrowser's command line to find and extract, from YOUR game install:
         Snake's skeleton (sna0_main0_def.fmdl), help bones (.frdv), the human rig (human_finger.frig),
         and every player animation archive (.mtar) under Assets/tpp/motion/mtar/player2/ (facial archives skipped).
    4. FoxBatch bakes every clip onto Snake's skeleton (IK, rig units, help bones solved by FoxBrowser's code)
       -> one skeleton-only FBX + root-motion sidecar per clip.
    5. Blender (several workers in parallel) converts each FBX into an animation-only GLB with root motion on [Root].
    6. Writes manifest.csv and logs, then removes the work folder (unless -KeepIntermediate).
#>
param(
    [Parameter(Mandatory = $true)][string]$GameDir,
    [Parameter(Mandatory = $true)][string]$OutDir,
    [Parameter(Mandatory = $true)][string]$FoxBrowserDir,
    [Parameter(Mandatory = $true)][string]$BlenderExe,
    [int]$Workers = 0,
    [string]$Only = "",              # optional wildcard on archive names, e.g. "player2_jump" (for testing)
    [switch]$KeepIntermediate
)
$ErrorActionPreference = "Stop"
$PkgDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$t0 = Get-Date

function Write-Step($msg) { Write-Host ""; Write-Host "=== $msg" -ForegroundColor Cyan }
function Fail($msg) { Write-Host ""; Write-Host "ERROR: $msg" -ForegroundColor Red; exit 1 }

# ---------------------------------------------------------------- 1. checks
Write-Step "1/6 Checking requirements"
$GameDir = $GameDir.Trim('"').TrimEnd('\')
if (Test-Path (Join-Path $GameDir "master\chunk0.dat")) { $Master = Join-Path $GameDir "master" }
elseif (Test-Path (Join-Path $GameDir "chunk0.dat")) { $Master = $GameDir }
else { Fail "Can't find chunk0.dat in '$GameDir' or '$GameDir\master'. Point to the MGS_TPP install folder." }
Write-Host "Game data:  $Master"

$FoxBrowserDir = $FoxBrowserDir.Trim('"').TrimEnd('\')
$FoxExe = Join-Path $FoxBrowserDir "FoxBrowser.exe"
if (-not (Test-Path $FoxExe)) { Fail "FoxBrowser.exe not found in '$FoxBrowserDir'." }
if (-not (Test-Path (Join-Path $FoxBrowserDir "dict"))) { Fail "FoxBrowser's 'dict' folder not found next to FoxBrowser.exe." }
Write-Host "FoxBrowser: $FoxExe"

$BlenderExe = $BlenderExe.Trim('"')
if (-not (Test-Path $BlenderExe)) { Fail "Blender not found at '$BlenderExe'." }
Write-Host "Blender:    $BlenderExe"

$rt = ""
try { $rt = (& dotnet --list-runtimes 2>$null) -join "`n" } catch { }
if ($rt -notmatch "Microsoft\.NETCore\.App 1[0-9]\.") {
    Fail ".NET 10 runtime not found. Install the '.NET Runtime 10' (x64) from https://dotnet.microsoft.com/download/dotnet/10.0"
}

$OutDir = $OutDir.Trim('"').TrimEnd('\')
New-Item -ItemType Directory -Force $OutDir | Out-Null
$Work = Join-Path $OutDir "_pipeline_work"
$Rt = Join-Path $Work "foxbatch"; $Src = Join-Path $Work "source"; $MtarDir = Join-Path $Src "mtar"
$Batch = Join-Path $Work "batch"; $Logs = Join-Path $OutDir "logs"
foreach ($d in @($Work, $Rt, $Src, $MtarDir, $Batch, $Logs)) { New-Item -ItemType Directory -Force $d | Out-Null }
if ($Workers -le 0) { $Workers = [Math]::Max(1, [Math]::Min(6, [int]([Environment]::ProcessorCount / 2))) }
Write-Host "Output:     $OutDir   (work folder: $Work)   Blender workers: $Workers"

# ---------------------------------------------------------------- 2. unpack FoxBrowser libraries
Write-Step "2/6 Unpacking FoxBrowser's libraries from your FoxBrowser.exe"
if (-not (Test-Path (Join-Path $Rt "FoxBrowser.Core.dll"))) {
    Add-Type -TypeDefinition @"
using System; using System.IO; using System.IO.Compression; using System.Text;
public static class FoxBundle {
  // .NET single-file bundle reader (bundle format v6): writes the app's own DLLs, skipping framework/UI assemblies.
  static readonly byte[] Sig = {0x8b,0x12,0x02,0xb9,0x6a,0x61,0x20,0x38,0x72,0x7b,0x93,0x02,0x14,0xd7,0xa0,0x32,
                                0x13,0xf5,0xb9,0xe6,0xef,0xae,0x33,0x18,0xee,0x3b,0x2d,0xce,0x24,0xb3,0x6a,0xae};
  static int Find(byte[] d, byte[] s) {
    for (int i = 0; i <= d.Length - s.Length; i++) { int j = 0; while (j < s.Length && d[i+j] == s[j]) j++; if (j == s.Length) return i; }
    return -1;
  }
  static string Str(byte[] d, ref long p) {
    int n = 0, sh = 0; byte b;
    do { b = d[p++]; n |= (b & 0x7f) << sh; sh += 7; } while (b >= 0x80);
    string s = Encoding.UTF8.GetString(d, (int)p, n); p += n; return s;
  }
  public static int Unpack(string exe, string outDir) {
    byte[] d = File.ReadAllBytes(exe);
    int i = Find(d, Sig); if (i < 8) throw new Exception("not a .NET single-file bundle");
    long p = BitConverter.ToInt64(d, i - 8);
    int major = BitConverter.ToInt32(d, (int)p); int count = BitConverter.ToInt32(d, (int)p + 8); p += 12;
    Str(d, ref p); p += 8 * 4 + 8;
    int written = 0;
    for (int k = 0; k < count; k++) {
      long off = BitConverter.ToInt64(d, (int)p), size = BitConverter.ToInt64(d, (int)p + 8);
      long csz = major >= 6 ? BitConverter.ToInt64(d, (int)p + 16) : 0; p += major >= 6 ? 24 : 16;
      p += 1; string path = Str(d, ref p);
      if (!path.EndsWith(".dll") || path.StartsWith("System.") || path.StartsWith("Microsoft.") || path.StartsWith("Avalonia")
          || path.StartsWith("Skia") || path.StartsWith("HarfBuzz") || path.Contains("/")) continue;
      byte[] raw;
      if (csz > 0) {
        using (var ms = new MemoryStream(d, (int)off, (int)csz)) using (var z = new DeflateStream(ms, CompressionMode.Decompress))
        using (var o = new MemoryStream()) { z.CopyTo(o); raw = o.ToArray(); }
      } else { raw = new byte[size]; Array.Copy(d, off, raw, 0, size); }
      File.WriteAllBytes(Path.Combine(outDir, Path.GetFileName(path)), raw); written++;
    }
    return written;
  }
}
"@
    $n = [FoxBundle]::Unpack($FoxExe, $Rt)
    Write-Host "Unpacked $n libraries."
}
Copy-Item (Join-Path $PkgDir "foxbatch\*") $Rt -Force
if (-not (Test-Path (Join-Path $Rt "dict"))) { Copy-Item (Join-Path $FoxBrowserDir "dict") (Join-Path $Rt "dict") -Recurse -Force }
foreach ($need in @("FoxBrowser.Core.dll", "FoxBrowser.Native.dll", "MgsvModBldr.Tools.Mtar.dll")) {
    if (-not (Test-Path (Join-Path $Rt $need))) { Fail "$need missing after unpacking. This FoxBrowser version may be incompatible." }
}
$FoxBatch = Join-Path $Rt "FoxBatch.exe"

# FoxBrowser CLI helper. Only known commands are passed: an unknown argument would open FoxBrowser's window instead.
function Invoke-Fox([string[]]$FoxArgs, [string]$Tag) {
    $o = Join-Path $Work "fox_$Tag.out.txt"; $e = Join-Path $Work "fox_$Tag.err.txt"
    $quoted = $FoxArgs | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }
    $p = Start-Process -FilePath $FoxExe -ArgumentList $quoted -WorkingDirectory $FoxBrowserDir -NoNewWindow `
         -RedirectStandardOutput $o -RedirectStandardError $e -PassThru
    if (-not $p.WaitForExit(1800000)) { $p.Kill(); Fail "FoxBrowser ($Tag) timed out." }
    return Get-Content $o -Encoding UTF8
}

# ---------------------------------------------------------------- 3. find + extract from the game
Write-Step "3/6 Finding and extracting Snake's skeleton, rig and animation archives from your game (a few minutes)"
$model = "chunk0.dat/Assets/tpp/pack/player/parts/plparts_normal.fpk/Assets/tpp/chara/sna/Scenes/sna0_main0_def.fmdl"
$frdv  = "chunk0.dat/Assets/tpp/pack/player/parts/plparts_normal.fpk/Assets/tpp/chara/sna/Scenes/sna0_main0_def.frdv"
$fmdlPath = Join-Path $Src "sna0_main0_def.fmdl"; $frdvPath = Join-Path $Src "sna0_main0_def.frdv"; $frigPath = Join-Path $Src "human_finger.frig"
if (-not (Test-Path $frigPath)) {
    $frigHit = Invoke-Fox @("search", "ext:frig", "name:human_finger", "-cap", "5", "-root", $Master) "search_frig" |
               Where-Object { $_ -match "`t" } | Select-Object -First 1
    if (-not $frigHit) { Fail "Couldn't find human_finger.frig in the game data." }
    $frig = ($frigHit -split "`t")[0]
    Invoke-Fox @("extract", $model, $frdv, $frig, "-root", $Master, "-o", $Src) "extract_base" | Out-Null
}
foreach ($f in @($fmdlPath, $frdvPath, $frigPath)) { if (-not (Test-Path $f)) { Fail "Extraction failed: $f (see $Work\fox_extract_base.err.txt)" } }
Write-Host "Skeleton, help bones and rig extracted."

$hits = Invoke-Fox @("search", "ext:mtar", "path:player2", "-cap", "100000", "-root", $Master) "search_mtar" | Where-Object { $_ -match "`t" }
$byName = @{}
foreach ($h in $hits) {
    $parts = $h -split "`t"; $path = $parts[0]; $size = [long]$parts[1]
    $name = ($path -split "/")[-1]
    if ($name -notlike "*.mtar" -or $path -notlike "*/player2/*" -or $name -match "facial") { continue }
    if ($Only -and ($name -notlike "*$Only*")) { continue }
    $cur = $byName[$name]
    # prefer the patched copy in 0/00.dat, else the largest copy
    $better = (-not $cur) -or ($path.StartsWith("0/00.dat") -and -not $cur.Path.StartsWith("0/00.dat")) -or
              ((-not $cur.Path.StartsWith("0/00.dat")) -and -not $path.StartsWith("0/00.dat") -and $size -gt $cur.Size)
    if ($better) { $byName[$name] = [pscustomobject]@{ Path = $path; Size = $size } }
}
if ($byName.Count -eq 0) { Fail "No player animation archives found (search output: $Work\fox_search_mtar.out.txt)." }
$todo = $byName.Keys | Sort-Object | Where-Object { -not (Test-Path (Join-Path $MtarDir $_)) }
Write-Host "Found $($byName.Count) player animation archives (facial skipped); $(@($todo).Count) to extract."
$chunk = @()
foreach ($name in $todo) {
    $chunk += $byName[$name].Path
    if ($chunk.Count -ge 40) { Invoke-Fox (@("extract") + $chunk + @("-root", $Master, "-o", $MtarDir)) "extract_mtar" | Out-Null; $chunk = @() }
}
if ($chunk.Count -gt 0) { Invoke-Fox (@("extract") + $chunk + @("-root", $Master, "-o", $MtarDir)) "extract_mtar" | Out-Null }
$mtars = Get-ChildItem $MtarDir -Filter *.mtar | Where-Object { $byName.ContainsKey($_.Name) } | Sort-Object Name
if ($mtars.Count -lt $byName.Count) { Write-Host "WARNING: only $($mtars.Count) of $($byName.Count) archives extracted." -ForegroundColor Yellow }

# ---------------------------------------------------------------- 4. bake
Write-Step "4/6 Baking every clip onto Snake's skeleton with FoxBatch ($($mtars.Count) archives)"
$i = 0
foreach ($m in $mtars) {
    $i++
    Write-Host ("  [{0,3}/{1}] {2}" -f $i, $mtars.Count, $m.BaseName)
    $ErrorActionPreference = "Continue"   # PS 5.1: redirected stderr from a native exe must not abort the script
    & $FoxBatch --model $fmdlPath --frig $frigPath --frdv $frdvPath --mtar $m.FullName --out $Batch --no-mesh --skip-existing `
        *>> (Join-Path $Logs "foxbatch.log")
    if ($LASTEXITCODE -ne 0) { Write-Host "    FoxBatch exit code $LASTEXITCODE (see logs\foxbatch.log)" -ForegroundColor Yellow }
    $ErrorActionPreference = "Stop"
}
$manifest = Join-Path $Batch "manifest.csv"
if (-not (Test-Path $manifest)) { Fail "FoxBatch produced no manifest; see $Logs\foxbatch.log" }

# ---------------------------------------------------------------- 5. Blender
Write-Step "5/6 Converting to GLB with $Workers Blender workers (the longest step: roughly 15 min for all clips)"
$py = Join-Path $PkgDir "blender\batch_fbx_to_anim_glb.py"
$fbxRoot = Join-Path $Batch "fbx"
$procs = @()
for ($w = 0; $w -lt $Workers; $w++) {
    $procs += Start-Process -FilePath $BlenderExe -PassThru -WindowStyle Hidden `
        -RedirectStandardOutput (Join-Path $Logs "blender_stdout_$w.txt") -RedirectStandardError (Join-Path $Logs "blender_stderr_$w.txt") `
        -ArgumentList @("-b", "--factory-startup", "-noaudio", "--python", "`"$py`"", "--", "`"$fbxRoot`"", "`"$OutDir`"", "$w", "$Workers")
}
$total = (Get-ChildItem $fbxRoot -Recurse -Filter *.fbx).Count
while (($procs | Where-Object { -not $_.HasExited }).Count -gt 0) {
    Start-Sleep -Seconds 15
    $done = (Get-ChildItem $OutDir -Recurse -Filter *.glb -ErrorAction SilentlyContinue | Where-Object { $_.FullName -notlike "$Work*" }).Count
    Write-Host ("  {0} / {1} GLBs" -f $done, $total)
}

# ---------------------------------------------------------------- 6. finish
Write-Step "6/6 Finishing"
Get-ChildItem $OutDir -Filter "blender_worker_*.log" | Move-Item -Destination $Logs -Force
Copy-Item $manifest (Join-Path $OutDir "manifest.csv") -Force
$glbs = (Get-ChildItem $OutDir -Recurse -Filter *.glb | Where-Object { $_.FullName -notlike "$Work*" })
$errors = @(Get-ChildItem $Logs -Filter "blender_worker_*.log" | Get-Content | Where-Object { $_ -like "error*" })
$mb = [Math]::Round((($glbs | Measure-Object Length -Sum).Sum) / 1MB)
Write-Host "GLBs: $($glbs.Count) of $total clips ($mb MB). Conversion errors: $($errors.Count)."
if ($errors.Count -gt 0) { Write-Host "See $Logs\blender_worker_*.log for the failed clips." -ForegroundColor Yellow }
if (-not $KeepIntermediate -and $errors.Count -eq 0 -and $glbs.Count -ge $total) {
    Remove-Item $Work -Recurse -Force
    Write-Host "Removed the work folder."
} else {
    Write-Host "Kept the work folder: $Work (re-running the pipeline resumes and skips finished clips)."
}
Write-Host ("Done in {0:N0} minutes. Animations: {1}" -f ((Get-Date) - $t0).TotalMinutes, $OutDir) -ForegroundColor Green
