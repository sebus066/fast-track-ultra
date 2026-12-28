CFLAGS = -O2 -Wall -Wextra -Wno-deprecated-declarations -Wno-four-char-constants -mmacosx-version-min=13.0 -fvisibility=hidden
CADRES = -framework IOKit -framework CoreFoundation
PILOTE = build/FastTrackUltra.driver
IDENTITE ?= Developer ID Application

all: $(PILOTE) build/essai_moteur build/essai_pilote

$(PILOTE): src/pilote.c src/moteur.c src/moteur.h src/Info.plist
	mkdir -p $@/Contents/MacOS
	cp src/Info.plist $@/Contents/
	clang $(CFLAGS) -arch arm64 -arch x86_64 -bundle src/pilote.c src/moteur.c $(CADRES) -framework CoreAudio -o $@/Contents/MacOS/FastTrackUltra
	codesign -f -s "$(IDENTITE)" -o runtime --timestamp $@
	touch $@

build/essai_moteur: essais/essai_moteur.c src/moteur.c src/moteur.h
	mkdir -p build
	clang $(CFLAGS) essais/essai_moteur.c src/moteur.c $(CADRES) -o $@

build/essai_pilote: essais/essai_pilote.c
	mkdir -p build
	clang $(CFLAGS) -Wno-unused-parameter essais/essai_pilote.c $(CADRES) -framework CoreAudio -o $@

essai: all
	./build/essai_pilote

.PHONY: all essai

installer: $(PILOTE)
	./scripts/installer.sh

desinstaller:
	./scripts/desinstaller.sh

.PHONY: installer desinstaller

build/bip: essais/bip.c
	mkdir -p build
	clang $(CFLAGS) $< -framework AudioToolbox -framework CoreFoundation -o $@

build/etat: essais/etat.c
	mkdir -p build
	clang $(CFLAGS) $< -framework CoreAudio -framework CoreFoundation -o $@

bip: build/bip
	./build/bip

etat: build/etat
	./build/etat

.PHONY: bip etat

build/niveau: essais/niveau.c
	mkdir -p build
	clang $(CFLAGS) $< -framework AudioToolbox -framework CoreFoundation -o $@

niveau: build/niveau
	./build/niveau

.PHONY: niveau

build/midi: essais/midi.c
	mkdir -p build
	clang $(CFLAGS) $< -framework CoreMIDI -framework CoreFoundation -o $@

midi: build/midi
	./build/midi

.PHONY: midi

build/endurance: essais/endurance.c
	mkdir -p build
	clang $(CFLAGS) $< -framework CoreAudio -framework CoreFoundation -o $@

endurance: build/endurance
	./build/endurance

.PHONY: endurance

notice:
	node docs/source/notice.mjs

banniere: docs/source/banniere.swift
	mkdir -p build
	swiftc -O $< -o build/banniere
	./build/banniere docs/banniere.png

outils: build/ecoute build/bip build/etat build/niveau build/midi build/endurance

.PHONY: notice banniere outils

# Le moteur face à une carte simulée : ni matériel ni son. Avec les contrôles de mémoire de clang.
build/essai_simule: essais/essai_simule.c src/moteur.c src/moteur.h
	mkdir -p build
	clang $(CFLAGS) -g -fsanitize=address,undefined $< $(CADRES) -o $@

# Les réglages vus par macOS, avec un faux hôte : table de mixage, écoute, mémoire des réglages.
build/essai_reglages: essais/essai_reglages.c src/pilote.c src/moteur.c src/moteur.h
	mkdir -p build
	clang $(CFLAGS) -g -fsanitize=address,undefined $< src/moteur.c $(CADRES) -framework CoreAudio -o $@

simulation: build/essai_simule build/essai_reglages
	./build/essai_simule
	./build/essai_reglages

.PHONY: simulation

build/ecoute: essais/ecoute.c
	mkdir -p build
	clang $(CFLAGS) $< -framework CoreAudio -framework CoreFoundation -o $@

# La carte envoie ses entrées 1 à 4 dans les deux écouteurs de son casque, sans logiciel ouvert.
ecoute: build/ecoute
	./build/ecoute centre

ecoute-non: build/ecoute
	./build/ecoute coupee

.PHONY: ecoute ecoute-non

# L'app de réglage. Elle contient le pilote et sait l'installer.
APP = build/Fast Track Ultra.app
SOURCES_APP = app/Table.swift app/Effet.swift app/Mixage.swift app/CoreAudio.swift app/EffetMac.swift app/Ensemble.swift app/Installation.swift app/Bip.swift app/Midi.swift app/Carte.swift app/Interface.swift app/Prises.swift app/Effets.swift app/Lancement.swift

app: build/app.fait
build/app.fait: $(SOURCES_APP) app/Info.plist app/droits.plist app/icone.swift $(PILOTE)
	rm -rf "$(APP)" build/icone.iconset
	mkdir -p "$(APP)/Contents/MacOS" "$(APP)/Contents/Resources" build/icone.iconset
	cp app/Info.plist "$(APP)/Contents/"
	swiftc -parse-as-library app/icone.swift -o build/icone && ./build/icone build/icone.iconset
	iconutil -c icns build/icone.iconset -o "$(APP)/Contents/Resources/Icone.icns"
	swiftc -O -parse-as-library -target arm64-apple-macos13.0 $(SOURCES_APP) -o build/app-arm64 & \
	swiftc -O -parse-as-library -target x86_64-apple-macos13.0 $(SOURCES_APP) -o build/app-x86_64 && wait $$!
	lipo -create build/app-arm64 build/app-x86_64 -o "$(APP)/Contents/MacOS/FastTrackUltra"
	ditto $(PILOTE) "$(APP)/Contents/Resources/FastTrackUltra.driver"
	codesign -f -s "$(IDENTITE)" -o runtime --timestamp --entitlements app/droits.plist "$(APP)"
	touch $@

ouvrir: app
	open "$(APP)"

build/essai_table: app/Table.swift app/Effet.swift app/Mixage.swift app/Bip.swift app/Midi.swift app/essai_table.swift
	mkdir -p build
	swiftc -parse-as-library $^ -o $@

# L'interface avec de faux niveaux : gestes à la souris et images de contrôle dans build/.
build/essai_interface: $(SOURCES_APP) app/essai_interface.swift
	mkdir -p build
	swiftc -D ESSAI -parse-as-library -target $(shell uname -m)-apple-macos13.0 $^ -o $@

essai-interface: build/essai_interface
	perl -e "alarm 60; exec @ARGV" ./build/essai_interface build

.PHONY: essai-interface

# L'écoute double sur la vraie carte, en silence.
build/essai_ensemble: app/CoreAudio.swift app/Table.swift app/Effet.swift app/EffetMac.swift app/Ensemble.swift app/Midi.swift app/essai_ensemble.swift
	mkdir -p build
	swiftc -parse-as-library $^ -o $@

essai-ensemble: build/essai_ensemble
	./build/essai_ensemble

.PHONY: essai-ensemble

# L'effet calculé par le Mac, hors de tout appareil : durées, saturation, claquements, charge.
build/essai_effet: app/Table.swift app/Effet.swift app/EffetMac.swift app/essai_effet.swift
	mkdir -p build
	swiftc -O -parse-as-library $^ -o $@

simulation: essai_table_lance essai_effet_lance
essai_effet_lance: build/essai_effet
	./build/essai_effet
essai_table_lance: build/essai_table
	./build/essai_table

# L'image disque à double-cliquer : l'app y sert d'installeur.
VERSION = $(shell plutil -extract CFBundleShortVersionString raw app/Info.plist)
IMAGE = build/Fast-Track-Ultra-$(VERSION).dmg

installeur: $(IMAGE)
$(IMAGE): build/app.fait docs/Notice-Fast-Track-Ultra.pdf scripts/image.sh
	./scripts/image.sh "$(APP)" $@ "$(IDENTITE)"

# Certification par Apple. PROFIL : accès enregistré avec « xcrun notarytool store-credentials ».
certifier: $(IMAGE)
	@test -n "$(PROFIL)" || { echo "Indiquez PROFIL=..."; exit 1; }
	xcrun notarytool submit $(IMAGE) --keychain-profile "$(PROFIL)" --wait
	xcrun stapler staple $(IMAGE)
	spctl -a -t open --context context:primary-signature -v $(IMAGE)

build/essai_installation: app/Installation.swift app/essai_installation.swift
	mkdir -p build
	swiftc -parse-as-library $^ -o $@

essai-installation: build/essai_installation build/app.fait
	./build/essai_installation "$(APP)"

.PHONY: app ouvrir essai_table_lance installeur certifier essai-installation
