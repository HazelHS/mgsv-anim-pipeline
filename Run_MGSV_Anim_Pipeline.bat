@echo off
setlocal EnableExtensions EnableDelayedExpansion
title MGSV TPP animation -^> GLB pipeline
cd /d "%~dp0"

echo ============================================================================
echo  MGSV: The Phantom Pain - player animations to GLB
echo  Exports Snake's gameplay animations as animation-only GLB files
echo  (skeleton + motion, with root motion). See README.md for details.
echo ============================================================================
echo.
echo  Press Enter to accept the [default] shown for each question.
echo.

rem ---- defaults: last run's answers, else auto-detected
set "D_GAME=" & set "D_OUT=" & set "D_FOX=" & set "D_BLENDER="
for /f "usebackq tokens=1,* delims==" %%a in (`powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\detect.ps1" -PkgRoot "%~dp0."`) do set "D_%%a=%%b"

rem ---- 1. output folder
echo 1) Where should the finished animations go?
set "OUT="
set /p "OUT=   Output folder [!D_OUT!]: "
if "!OUT!"=="" set "OUT=!D_OUT!"
if defined OUT set "OUT=!OUT:"=!"
echo.

rem ---- 2. game folder
echo 2) Where is Metal Gear Solid V: The Phantom Pain installed?
echo    (the MGS_TPP folder, e.g. ...\steamapps\common\MGS_TPP)
set "GAME="
set /p "GAME=   Game folder [!D_GAME!]: "
if "!GAME!"=="" set "GAME=!D_GAME!"
if defined GAME set "GAME=!GAME:"=!"
if not exist "!GAME!\master\chunk0.dat" if not exist "!GAME!\chunk0.dat" (
    echo.
    echo    ERROR: chunk0.dat not found in "!GAME!" or its master folder.
    goto :fail
)
echo.

rem ---- 3. FoxBrowser
echo 3) Where is FoxBrowser? (the folder containing FoxBrowser.exe and its dict folder)
set "FOX="
set /p "FOX=   FoxBrowser folder [!D_FOX!]: "
if "!FOX!"=="" set "FOX=!D_FOX!"
if defined FOX set "FOX=!FOX:"=!"
if not exist "!FOX!\FoxBrowser.exe" (
    echo.
    echo    ERROR: FoxBrowser.exe not found in "!FOX!".
    goto :fail
)
echo.

rem ---- 4. Blender
echo 4) Which Blender should be used? (blender.exe, version 4.2 or newer; tested with 4.5)
set "BLENDER="
set /p "BLENDER=   blender.exe [!D_BLENDER!]: "
if "!BLENDER!"=="" set "BLENDER=!D_BLENDER!"
if defined BLENDER set "BLENDER=!BLENDER:"=!"
if not exist "!BLENDER!" (
    echo.
    echo    ERROR: "!BLENDER!" not found.
    goto :fail
)

rem ---- remember answers for next time
> "%~dp0settings.txt" (
    echo GAME=!GAME!
    echo OUT=!OUT!
    echo FOX=!FOX!
    echo BLENDER=!BLENDER!
)

echo.
echo ----------------------------------------------------------------------------
echo  Output:     !OUT!
echo  Game:       !GAME!
echo  FoxBrowser: !FOX!
echo  Blender:    !BLENDER!
echo.
echo  This takes about 20-30 minutes and needs about 6 GB of free space on the
echo  output drive while running (about 0.7 GB when finished).
echo ----------------------------------------------------------------------------
set "GO="
set /p "GO=Start now? [Y/n]: "
if /i "!GO!"=="n" goto :end

powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\pipeline.ps1" -GameDir "!GAME!" -OutDir "!OUT!" -FoxBrowserDir "!FOX!" -BlenderExe "!BLENDER!"
if errorlevel 1 goto :fail
echo.
echo Finished. Your animations are in: !OUT!
goto :end

:fail
echo.
echo The pipeline stopped with an error (see the messages above).
:end
echo.
pause
endlocal
