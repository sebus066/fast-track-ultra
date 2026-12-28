#!/bin/zsh
# Retire le pilote et relance le service audio.
set -e
sudo rm -rf /Library/Audio/Plug-Ins/HAL/FastTrackUltra.driver
sudo killall coreaudiod
echo "Pilote retiré."
