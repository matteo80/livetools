@echo off
rem Avvia l'interfaccia grafica di LiveTools (chiede i permessi di Amministratore)
start "" powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0LiveTools.ps1"
