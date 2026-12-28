#!/bin/zsh
# Installe le pilote et relance le service audio (le son du Mac se coupe une seconde).
set -e
cd "${0:A:h}/.."
source=build/FastTrackUltra.driver
cible=/Library/Audio/Plug-Ins/HAL/FastTrackUltra.driver
[[ -d $source ]] || { echo "Lancez d'abord : make"; exit 1; }
codesign --verify --strict "$source"
echo "Le mot de passe administrateur va être demandé."
sudo rm -rf "$cible"
sudo ditto "$source" "$cible"
sudo chown -R root:wheel "$cible"
sudo killall coreaudiod
echo "Installé. « Fast Track Ultra » apparaît dans Réglages Système > Son."
