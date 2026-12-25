@echo off
chcp 65001 >nul
title Демонстрация Практической работы № 4 — Управление роботом и испытания в Gazebo Harmonic (ROS 2 Jazzy)
wsl -d Ubuntu-24.04 -u sssdan -- bash -lc "chmod +x ~/demo_pr4.sh && ~/demo_pr4.sh"
pause
