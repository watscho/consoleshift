# ConsoleShift build. `make help` lists the commands.
APP      := ConsoleShift
BUNDLE   := build/$(APP).app
TESTAPP  := build/test/$(APP).app
BREW     ?= $(or $(HOMEBREW_PREFIX),/opt/homebrew)
OPENSSL  := $(BREW)/opt/openssl@3
OPUS     := $(BREW)/opt/opus
CC       := clang
MACOS    := 26.0

# ---- Protocol library: chiaki-ng. What its internet part, holepunch.c, takes from other libraries comes from src/Online
CHIAKI   := third_party/chiaki-ng/lib
LIBSKIP  := ffmpegdecoder pidecoder aia aia_openssl
LIBSRC   := $(filter-out $(LIBSKIP:%=$(CHIAKI)/src/%.c),$(wildcard $(CHIAKI)/src/*.c)) \
            $(CHIAKI)/src/remote/holepunch.c $(CHIAKI)/src/remote/rudp.c $(CHIAKI)/src/remote/rudpsendbuffer.c \
            third_party/generated/takion.pb.c $(wildcard third_party/nanopb/*.c) \
            $(wildcard third_party/jerasure/src/*.c) $(wildcard third_party/gf-complete/src/*.c)
APPSRC   := $(wildcard src/*.m src/*/*.m)

BASE     := -O2 -arch arm64 -mmacosx-version-min=$(MACOS) -Wno-deprecated-declarations -MMD -MP
LIBFLAGS := $(BASE) -DPB_C99_STATIC_ASSERT -Ithird_party/generated -I$(CHIAKI)/include -I$(CHIAKI)/src \
            -Ithird_party/nanopb -Ithird_party/jerasure/include -Ithird_party/gf-complete/include \
            -I$(OPENSSL)/include -I$(OPUS)/include -Isrc/Online/include
APPFLAGS := $(BASE) -fobjc-arc -Wall -Wno-unused-variable -Isrc/App -Isrc/Video -Isrc/Console -Isrc/Input \
            -Isrc/Support -Isrc/Online -Isrc/Online/include -Ithird_party/generated -I$(CHIAKI)/include -I$(CHIAKI)/src -Ithird_party/nanopb
STATIC   := $(OPENSSL)/lib/libcrypto.a $(OPUS)/lib/libopus.a
FRAMEWORKS := AppKit CoreGraphics AVFoundation AudioToolbox CoreMedia CoreImage CoreVideo QuartzCore CoreAudio IOKit CoreServices WebKit GameController CoreHaptics Metal UniformTypeIdentifiers VideoToolbox

LIBOBJ   := $(LIBSRC:%.c=build/obj/%.o)
APPOBJ   := $(APPSRC:%.m=build/obj/%.o)
TESTOBJ  := $(APPSRC:%.m=build/obj-test/%.o)

.PHONY: all run install test package dmg setup screenshots benchmark format verify clean help
.DEFAULT_GOAL := all
MAKEFLAGS += -j$(shell sysctl -n hw.ncpu)

all: $(BUNDLE) ## Build build/ConsoleShift.app
	@echo "Ready: $(BUNDLE)"

run: $(BUNDLE) ## Build and open the app
	@! pgrep -qf "^$(CURDIR)/$(BUNDLE)/" || { echo "The old $(APP) is still open. Quit it with ⌘Q and run this again"; exit 1; }
	open "$(BUNDLE)"

install: $(BUNDLE) ## Build and copy the app to /Applications
	@! pgrep -qx $(APP) || { echo "Quit $(APP) first"; exit 1; }
	rm -rf "/Applications/$(APP).app"
	cp -R "$(BUNDLE)" /Applications/
	@echo "Ready: /Applications/$(APP).app"

test: $(TESTAPP) ## Build the test app and run all self-tests, no console needed
	./tests/run.sh "$(TESTAPP)" $(ONLY)

package: $(BUNDLE) ## Put the app, the guide and the sources into dist/*.zip
	./scripts/package.sh "$(BUNDLE)"

dmg: $(BUNDLE) ## Make dist/ConsoleShift.dmg for a release
	./scripts/dmg.sh "$(BUNDLE)"

setup: ## Check this Mac and install what the build needs
	./scripts/setup.sh

screenshots: $(TESTAPP) ## Redraw the pictures in docs/images
	./scripts/screenshots.sh

benchmark: ## Measure what the open app costs this Mac, a minute with a game on the screen
	./scripts/benchmark.sh

format: ## Format src/ the way the project does it
	xcrun clang-format -i $(wildcard src/*.m src/*/*.[mh])

verify: ## Compare third_party/ with the official releases
	./scripts/verify-third-party.py

clean: ## Delete everything that was built
	rm -rf build dist

help: ## Show this list
	@awk -F':.*## ' '/^[a-z]+:.*## /{printf "  make %-12s %s\n", $$1, $$2}' $(MAKEFILE_LIST)

$(STATIC):
	@echo "Missing $@. Run: make setup"; exit 1

build/obj/%.o: %.c | $(STATIC)
	@mkdir -p $(@D)
	$(CC) $(LIBFLAGS) -c $< -o $@

build/obj/%.o: %.m | $(STATIC)
	@mkdir -p $(@D)
	$(CC) $(APPFLAGS) -c $< -o $@

build/obj-test/%.o: %.m | $(STATIC)
	@mkdir -p $(@D)
	$(CC) $(APPFLAGS) -DCONSOLESHIFT_TESTS -c $< -o $@

build/libchiaki.a: $(LIBOBJ)
	@rm -f $@
	ar rcs $@ $^

build/$(APP): $(APPOBJ) build/libchiaki.a
	$(CC) -arch arm64 -mmacosx-version-min=$(MACOS) $^ $(STATIC) $(FRAMEWORKS:%=-framework %) -o $@
	strip -S $@

build/$(APP)-tests: $(TESTOBJ) build/libchiaki.a
	$(CC) -arch arm64 -mmacosx-version-min=$(MACOS) $^ $(STATIC) $(FRAMEWORKS:%=-framework %) -o $@

NOTICES   := $(wildcard third_party/*/LICENSE.txt third_party/*/License.txt) THIRD_PARTY.md
RESOURCES := $(NOTICES) resources/Info.plist resources/AppIcon.icns $(wildcard resources/licenses/*) LICENSE scripts/bundle.sh

$(BUNDLE): build/$(APP) $(RESOURCES)
	./scripts/bundle.sh $< "$@"

$(TESTAPP): build/$(APP)-tests $(RESOURCES)
	./scripts/bundle.sh $< "$@" local.consoleshift-test

-include $(LIBOBJ:.o=.d) $(APPOBJ:.o=.d) $(TESTOBJ:.o=.d)
