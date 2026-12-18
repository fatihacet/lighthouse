APP := build/Lighthouse.app
INSTALL_DIR ?= /Applications

.PHONY: build test app install run cert icon clean

build:
	swift build

test:
	swift test

app:
	./scripts/build-app.sh

install: app
	pkill -x Lighthouse || true
	rm -rf "$(INSTALL_DIR)/Lighthouse.app"
	cp -R $(APP) "$(INSTALL_DIR)/"
	open "$(INSTALL_DIR)/Lighthouse.app"

run: app
	pkill -x Lighthouse || true
	open $(APP)

cert:
	./scripts/create-dev-cert.sh

icon:
	swift scripts/generate-icon.swift Resources/AppIcon.icns

clean:
	rm -rf .build build
