.PHONY: build app run check install clean packs recorded-packs

build:
	swift build

app:
	./scripts/build-app.sh

run: app
	open build/OpenThock.app

check:
	./scripts/check.sh

packs:
	./scripts/install-recorded-packs.sh

recorded-packs:
	python3 scripts/fetch-recorded-packs.py
	python3 scripts/fetch-keyslam-pack.py
	./scripts/install-recorded-packs.sh

install: app
	ditto build/OpenThock.app /Applications/OpenThock.app
	./scripts/install-recorded-packs.sh
	@echo "Installed to /Applications/OpenThock.app"

clean:
	rm -rf .build build
