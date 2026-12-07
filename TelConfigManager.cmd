@echo off
REM Lance TCM en Python (plus rapide). Sans Python (ou sans tkinter), bascule sur TCM.ps1.
REM Le test passe par "-c import tkinter" : le faux python du Microsoft Store (installe par defaut
REM sur Windows 11) existe meme sans Python, mais echoue ici au lieu d'ouvrir le Store.
cd /d "%~dp0"

python -c "import tkinter" >nul 2>&1
if %errorlevel%==0 goto python
py -3 -c "import tkinter" >nul 2>&1
if %errorlevel%==0 goto launcher
goto powershell

:python
start "" pythonw "%~dp0TCM.pyw" %*
exit /b 0

:launcher
start "" pyw -3 "%~dp0TCM.pyw" %*
exit /b 0

:powershell
powershell -ExecutionPolicy Bypass -File "%~dp0TCM.ps1" %*
