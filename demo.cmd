@echo off
REM Lanzador para Windows: ejecuta demo.ps1 sin tener que cambiar la politica de scripts.
REM Uso:  demo.cmd            (menu)      demo.cmd a05 java    (atajo directo)
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0demo.ps1" %*
