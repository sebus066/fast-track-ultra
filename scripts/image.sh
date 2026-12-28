#!/bin/zsh
# Fabrique l'image disque : l'app, qui sert d'installeur, et la notice.
set -e
app=$1; image=$2; identite=$3
d=$(mktemp -d); trap 'rm -rf "$d"' EXIT
codesign --verify --strict --deep "$app"
ditto "$app" "$d/${app:t}"
cp docs/Notice-Fast-Track-Ultra.pdf "$d/Notice.pdf"
rm -f "$image"
hdiutil create -quiet -volname "Fast Track Ultra" -srcfolder "$d" -fs HFS+ -format UDZO "$image"
[[ $identite == - ]] || codesign -s "$identite" --timestamp "$image"
hdiutil verify -quiet "$image"
echo "Prête : $image"
