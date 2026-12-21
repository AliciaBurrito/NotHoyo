CC      := x86_64-w64-mingw32-gcc
CFLAGS  := -O2 -Wall -Wextra -municode -DUNICODE -D_UNICODE -DPSAPI_VERSION=2 -Isrc/common
LDFLAGS := -s -static-libgcc

BUILD   := build
COMMON  := src/common/cmdline.c src/common/games.c src/common/log.c src/common/paths.c

PLUGINS     := $(HOME)/Library/Application Support/notproton/plugins
INSTALL_DIR := $(PLUGINS)/nothoyo
PATCH_DIR ?=

all: check-tools $(BUILD)/nothoyo.exe $(BUILD)/nothoyo_hook.dll $(BUILD)/nothoyo-steam $(BUILD)/libgstnothoyo.dylib \
     $(BUILD)/nothoyo_block.dylib

$(BUILD)/nothoyo.exe: src/launcher/*.c src/launcher/*.h src/common/*.c src/common/*.h | $(BUILD)
	$(CC) $(CFLAGS) -mwindows -o $@ src/launcher/*.c $(COMMON) $(LDFLAGS) -lws2_32

$(BUILD)/nothoyo_hook.dll: src/hook/*.c src/common/*.c src/common/*.h | $(BUILD)
	$(CC) $(CFLAGS) -shared -o $@ src/hook/*.c $(COMMON) $(LDFLAGS)

# The Steam helper runs on the Mac, natively or under Rosetta 2, for the installer and the scripts.
$(BUILD)/nothoyo-steam: src/steam/*.c src/steam/*.h | $(BUILD)
	clang -O2 -Wall -Wextra -arch arm64 -arch x86_64 -mmacosx-version-min=13.0 -o $@ src/steam/*.c

# The Steam helper with AddressSanitizer and UBSan, for its own tests. This Mac's architecture only.
$(BUILD)/nothoyo-steam-checked: src/steam/*.c src/steam/*.h | $(BUILD)
	clang -g -O1 -Wall -Wextra -fsanitize=address,undefined -fno-sanitize-recover=all \
	  -fno-omit-frame-pointer -o $@ src/steam/*.c

# The analytics block and the timeout fix, loaded into the game's Wine processes under Rosetta 2 or FEX.
$(BUILD)/nothoyo_block.dylib: src/block/*.c src/block/*.h src/common/blocked.h | $(BUILD)
	clang -O2 -Wall -Wextra -arch arm64 -arch x86_64 -mmacosx-version-min=13.0 -dynamiclib \
	  -fvisibility=hidden -lresolv -o $@ src/block/*.c

# The video playback fix. It's built on old headers and links no GStreamer library, so it works
# with any runner's GStreamer.
GST_VER    := 1.20.7
GST_SHA256 := 1757184a07b9703219e8b1961f81cb1dd64320d147fc045ac8eb499efbea79be
GST_INC    := $(BUILD)/gst-include
GLIB_CFLAGS = $(shell pkg-config --cflags-only-I glib-2.0) \
	-DGLIB_VERSION_MIN_REQUIRED=GLIB_VERSION_2_56 -DGLIB_VERSION_MAX_ALLOWED=GLIB_VERSION_2_56

$(BUILD)/libgstnothoyo.dylib: src/gst/nothoyo-gst.c VERSION $(GST_INC)/gst/gstversion.h | $(BUILD)
	clang -O2 -Wall -Wextra -arch arm64 -arch x86_64 -mmacosx-version-min=13.0 -dynamiclib \
	  -fvisibility=hidden -I$(GST_INC) $(GLIB_CFLAGS) -DNH_VERSION='"$(shell cat VERSION)"' \
	  -Wl,-undefined,dynamic_lookup -o $@ $<

# meson wants a newer bison than macOS has, so the generated headers are done by hand.
$(GST_INC)/gst/gstversion.h: | $(BUILD)
	rm -rf $(BUILD)/gst-src $(GST_INC) && mkdir -p $(BUILD)/gst-src $(GST_INC)/gst
	curl -fsSL -o $(BUILD)/gst-src/gst.tar.xz \
	  https://gstreamer.freedesktop.org/src/gstreamer/gstreamer-$(GST_VER).tar.xz
	echo "$(GST_SHA256)  $(BUILD)/gst-src/gst.tar.xz" | shasum -a 256 -c -s
	tar -xf $(BUILD)/gst-src/gst.tar.xz -C $(BUILD)/gst-src
	set -e; g=$(BUILD)/gst-src/gstreamer-$(GST_VER)/gst; \
	cp $$g/*.h $(GST_INC)/gst/; \
	sed -e 's/@GST_DISABLE_[A-Z_]*_DEFINE@/0/; s/^0$$//; s/@GSTCONFIG_BUILT_WITH_MSVC@/0/' \
	  $$g/gstconfig.h.in > $(GST_INC)/gst/gstconfig.h; \
	awk '/^gst_headers = files\(/,/\)/' $$g/meson.build | grep -o "'[a-z_-]*\.h'" | tr -d "'" \
	  | sed "s|^|$$g/|" | xargs glib-mkenums \
	  --fhead '#ifndef __GST_ENUM_TYPES_H__\n#define __GST_ENUM_TYPES_H__\n\n#include <glib-object.h>\n#include <gst/gstconfig.h>\n\nG_BEGIN_DECLS\n' \
	  --vhead 'GST_API GType @enum_name@_get_type (void);\n#define @ENUMPREFIX@_TYPE_@ENUMSHORT@ (@enum_name@_get_type())\n' \
	  --ftail '\nG_END_DECLS\n\n#endif\n' > $(GST_INC)/gst/gstenumtypes.h; \
	v=$(GST_VER); sed -e "s/@GST_VERSION_MAJOR@/$${v%%.*}/; s/@GST_VERSION_MINOR@/$$(echo $$v | cut -d. -f2)/" \
	  -e "s/@GST_VERSION_MICRO@/$${v##*.}/; s/@GST_VERSION_NANO@/0/" $$g/gstversion.h.in > $@
	rm -rf $(BUILD)/gst-src

$(BUILD):
	mkdir -p $@

# Lists the missing build tools and how to get them, so a build doesn't fail partway through.
# `brew bundle` installs everything in the Brewfile.
check-tools:
	@missing=""; \
	command -v clang > /dev/null \
	  || missing="$$missing\n  Xcode's command line tools: xcode-select --install"; \
	command -v $(CC) > /dev/null \
	  || missing="$$missing\n  mingw-w64: brew install mingw-w64"; \
	{ command -v glib-mkenums > /dev/null && pkg-config --exists glib-2.0 2> /dev/null; } \
	  || missing="$$missing\n  glib and pkgconf: brew install glib pkgconf"; \
	if [ -n "$$missing" ]; then \
	  printf '%b\n' "Building NotHoyo needs:$$missing\n\nOr install everything at once with: brew bundle" >&2; \
	  exit 1; \
	fi

# Builds NotHoyo.zip, with Install-NotHoyo.command to double-click, and nothoyo.sh on its own. The
# installer downloads the patch from the patch's own release.
DIST := $(BUILD)/dist/NotHoyo

dist: all
	rm -rf $(BUILD)/dist
	mkdir -p "$(DIST)/plugins/nothoyo"
	cp $(BUILD)/nothoyo.exe $(BUILD)/nothoyo_hook.dll $(BUILD)/nothoyo-steam $(BUILD)/nothoyo_block.dylib \
	   tools/nothoyo VERSION "$(DIST)/plugins/nothoyo/"
	mkdir -p "$(DIST)/plugins/nothoyo/gstreamer"
	cp $(BUILD)/libgstnothoyo.dylib "$(DIST)/plugins/nothoyo/gstreamer/"
	mkdir -p "$(DIST)/plugins/translations"
	cp -R plugin/translations/nothoyo "$(DIST)/plugins/translations/"
	rm "$(DIST)/plugins/translations/nothoyo/nothoyo.pot"
	cp plugin/nothoyo.conf "$(DIST)/plugins/"
	cp nothoyo.sh "$(DIST)/"
	install -m 755 Install-NotHoyo.command "$(DIST)/"
	cd $(BUILD)/dist && ditto -c -k --norsrc --noextattr --keepParent NotHoyo NotHoyo.zip
	cp nothoyo.sh $(BUILD)/dist/

# Installs this build. Set PATCH_DIR to try a local patch instead of the pinned release.
DEV := $(BUILD)/dev/NotHoyo

install: dist
	rm -rf $(BUILD)/dev && mkdir -p $(BUILD)/dev && cp -R "$(DIST)" "$(DEV)"
	if [ -n "$(PATCH_DIR)" ]; then \
	  test -f "$(PATCH_DIR)/jadeite.exe" || { echo "The patcher isn't in $(PATCH_DIR)"; exit 1; }; \
	  mkdir -p "$(DEV)/plugins/nothoyo/patch"; \
	  cp "$(PATCH_DIR)"/jadeite.exe "$(PATCH_DIR)"/launcher_payload.dll "$(PATCH_DIR)"/game_payload.dll \
	     "$(PATCH_DIR)"/LICENSE.txt "$(DEV)/plugins/nothoyo/patch/"; \
	fi
	sh "$(DEV)/nothoyo.sh" --plugin-only

pot:
	perl tools/pot . > plugin/translations/nothoyo/nothoyo.pot

uninstall:
	rm -rf "$(INSTALL_DIR)" "$(PLUGINS)/nothoyo.conf" "$(PLUGINS)/translations/nothoyo"
	rmdir "$(PLUGINS)/translations" 2> /dev/null || true

# The tests that need only this Mac: no Wine, no Steam and no network after the first build. A test
# that's missing a tool says so and is skipped. NOTPROTON_SRC is a NotProton checkout, for conf.sh.
TESTS := text block steam hypstore games sync dx12 update prelaunch xxmi install
NOTPROTON_SRC ?= external/NotProton
# The oldest NotProton the installer takes, read from its own message so the two can't drift.
NOTPROTON_MIN := $(shell sed -n 's/.*needs NotProton \([0-9.]*\) or newer.*/\1/p' nothoyo.sh)

test:
	@for t in $(TESTS); do sh tests/$$t.sh || exit 1; done
	@if [ -d "$(NOTPROTON_SRC)" ]; then sh tests/conf.sh "$(NOTPROTON_SRC)" \
	   && sh tests/conf.sh "$(NOTPROTON_SRC)" "v$(NOTPROTON_MIN)"; \
	 else echo "==> conf: skipped, as NOTPROTON_SRC=$(NOTPROTON_SRC) isn't a NotProton checkout"; fi
	@if command -v $(CC) > /dev/null; then \
	   $(CC) $(CFLAGS) -Isrc/launcher -Werror -fsyntax-only src/launcher/*.c src/hook/*.c src/common/*.c tests/fake_hoyo.c tests/unit.c; \
	 else echo "==> warnings: the Windows side is skipped, as mingw-w64 isn't installed"; fi
	@clang -Wall -Wextra -Werror -fsyntax-only src/steam/*.c src/block/*.c
	@$(MAKE) -s $(GST_INC)/gst/gstversion.h && clang -Wall -Wextra -Werror -fsyntax-only -I$(GST_INC) $(GLIB_CFLAGS) \
	  -DNH_VERSION='"0"' src/gst/nothoyo-gst.c
	@echo "==> warnings: none"
	@if command -v shellcheck > /dev/null; then shellcheck -x -P tests -s sh -S warning tools/nothoyo nothoyo.sh tests/*.sh Install-NotHoyo.command \
	   && echo "==> shellcheck: clean"; \
	 else echo "==> shellcheck: skipped, as it isn't installed"; fi

# The fake HoYoPlay and the unit tests under Wine, and the video playback fix against the
# runner's GStreamer. RUNNER is a runner's CrossOver folder, NotProton's newest by default.
RUNNER ?=

# Run before tagging a release, with TAG=v1.2.3 if the tag is known. Uses the network.
release-check:
	sh tests/release.sh $(TAG)

# The key that signs releases. Keep it out of the repo, with a backup somewhere safe, since updates
# can't be signed without it. Its password is asked for when it's made and at each make sign.
SIGNING_KEY ?= $(HOME)/.config/nothoyo/release-key.pem

# Makes the key once, then prints its public half for release_keys in tools/nothoyo.
release-key:
	@test ! -e "$(SIGNING_KEY)" || { echo "$(SIGNING_KEY) already exists, so nothing was made."; exit 1; }
	@mkdir -p "$(dir $(SIGNING_KEY))" && chmod 700 "$(dir $(SIGNING_KEY))"
	@umask 077 && /usr/bin/openssl ecparam -name secp384r1 -genkey -noout \
	  | /usr/bin/openssl ec -aes256 -out "$(SIGNING_KEY)" 2> /dev/null
	@echo "Made $(SIGNING_KEY). Enter its password once more for the public half."
	@$(MAKE) -s release-pubkey

# Prints the key's public half, the line that goes in release_keys.
release-pubkey:
	@/usr/bin/openssl ec -in "$(SIGNING_KEY)" -pubout -outform DER -out "$(BUILD)/release-key.der" \
	  || { rm -f "$(BUILD)/release-key.der"; echo "That password didn't open $(SIGNING_KEY)."; exit 1; }
	@/usr/bin/openssl base64 -A -in "$(BUILD)/release-key.der"; echo
	@rm -f "$(BUILD)/release-key.der"

# Signs what make release-check built. Upload NotHoyo.sha256 and NotHoyo.sha256.sig with the zip and
# nothoyo.sh. It only finishes if the keys built into tools/nothoyo accept the signature.
sign:
	@test -f $(BUILD)/dist/NotHoyo.zip || { echo "Run make release-check first."; exit 1; }
	@cd $(BUILD)/dist && { echo "NotHoyo $$(cat "$(CURDIR)/VERSION")"; /usr/bin/shasum -a 256 NotHoyo.zip nothoyo.sh; } \
	  > NotHoyo.sha256
	@/usr/bin/openssl dgst -sha256 -sign "$(SIGNING_KEY)" -out $(BUILD)/dist/NotHoyo.sha256.bin $(BUILD)/dist/NotHoyo.sha256
	@/usr/bin/openssl base64 -A -in $(BUILD)/dist/NotHoyo.sha256.bin > $(BUILD)/dist/NotHoyo.sha256.sig
	@rm $(BUILD)/dist/NotHoyo.sha256.bin
	@sh tools/nothoyo update verify $(BUILD)/dist "$$(cat VERSION)" \
	  || { echo "The keys in tools/nothoyo don't accept this signature."; exit 1; }
	@echo "Signed. Upload these from $(BUILD)/dist: NotHoyo.zip nothoyo.sh NotHoyo.sha256 NotHoyo.sha256.sig"

test-wine:
	NOTHOYO_RUNNER="$(RUNNER)" sh tests/run.sh
	NOTHOYO_RUNNER="$(RUNNER)" sh tests/gst.sh

# The real China HoYoPlay, installed under Wine with nothoyo.sh --cn. Needs a click in its
# setup, so it isn't part of test. SETUP is its exe, downloaded the first time if not given.
SETUP ?=

test-cn:
	RUNNER="$(RUNNER)" sh tests/cn.sh $(SETUP)

clean:
	rm -rf $(BUILD)

help:
	@echo "make                build everything into build/"
	@echo "make install        build and install into NotProton (PATCH_DIR=<folder> for a local patcher)"
	@echo "make uninstall      remove the installed plugin"
	@echo "make pot            update the template for translating NotHoyo's own words"
	@echo "make test           the tests that need only this Mac (NOTPROTON_SRC=<checkout> for conf.sh)"
	@echo "make release-check  before tagging: the zip, the binaries and the pinned downloads (TAG=v1.2.3)"
	@echo "make sign           after release-check: sign the release with SIGNING_KEY"
	@echo "make release-key    make the signing key once, and print what goes in tools/nothoyo"
	@echo "make release-pubkey print the signing key's public half again"
	@echo "make test-wine      the tests under Wine, with NotProton's runner (RUNNER=<CrossOver folder>)"
	@echo "make test-cn        install the real China HoYoPlay under Wine; needs a click (SETUP=<exe>)"
	@echo "make dist           NotHoyo.zip and nothoyo.sh for a release, in build/dist"
	@echo "make check-tools    say which build tools are missing; brew bundle installs them"
	@echo "make clean          remove build/"

.PHONY: all check-tools dist install pot uninstall clean help test test-wine test-cn release-check release-key release-pubkey sign
