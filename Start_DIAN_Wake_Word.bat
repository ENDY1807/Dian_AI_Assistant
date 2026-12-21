@echo off
title DIAN AI — Wake Word Listener ("Dian wake up")
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0services\pc-agent\wake_word_listener.ps1"
pause
