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

simulation: build/essai_simule
	./build/essai_simule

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
