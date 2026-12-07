CC      := x86_64-w64-mingw32-gcc
CFLAGS  := -O2 -Wall -Wextra -municode -DUNICODE -D_UNICODE -DPSAPI_VERSION=2 -Isrc/common
LDFLAGS := -s -static-libgcc

BUILD   := build
COMMON  := src/common/cmdline.c src/common/games.c src/common/log.c src/common/paths.c

PLUGINS     := $(HOME)/Library/Application Support/notproton/plugins
INSTALL_DIR := $(PLUGINS)/nothoyo
PATCH_DIR ?=

all: $(BUILD)/nothoyo.exe $(BUILD)/nothoyo_hook.dll $(BUILD)/nothoyo-steam $(BUILD)/libgstnothoyo.dylib

$(BUILD)/nothoyo.exe: src/launcher/*.c src/launcher/*.h src/common/*.c src/common/*.h | $(BUILD)
	$(CC) $(CFLAGS) -mwindows -o $@ src/launcher/*.c $(COMMON) $(LDFLAGS)

$(BUILD)/nothoyo_hook.dll: src/hook/*.c src/common/*.c src/common/*.h | $(BUILD)
	$(CC) $(CFLAGS) -shared -o $@ src/hook/*.c $(COMMON) $(LDFLAGS)

# The Steam helper runs on the Mac, on either kind of chip, for the installer and the scripts.
$(BUILD)/nothoyo-steam: src/steam/*.c src/steam/*.h | $(BUILD)
	clang -O2 -Wall -Wextra -arch arm64 -arch x86_64 -mmacosx-version-min=13.0 -o $@ src/steam/*.c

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

# The release: NotHoyo.zip and install.sh, both for a GitHub release. The installer fetches
# the patch from its own release.
DIST := $(BUILD)/dist/NotHoyo

dist: all
	rm -rf $(BUILD)/dist
	mkdir -p "$(DIST)/plugins/nothoyo"
	cp $(BUILD)/nothoyo.exe $(BUILD)/nothoyo_hook.dll $(BUILD)/nothoyo-steam \
	   tools/nothoyo VERSION "$(DIST)/plugins/nothoyo/"
	mkdir -p "$(DIST)/plugins/nothoyo/gstreamer"
	cp $(BUILD)/libgstnothoyo.dylib "$(DIST)/plugins/nothoyo/gstreamer/"
	cp plugin/nothoyo.conf "$(DIST)/plugins/"
	cp install.sh "$(DIST)/"
	cd $(BUILD)/dist && ditto -c -k --norsrc --noextattr --keepParent NotHoyo NotHoyo.zip
	cp install.sh $(BUILD)/dist/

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
	sh "$(DEV)/install.sh" --plugin-only

uninstall:
	rm -rf "$(INSTALL_DIR)" "$(PLUGINS)/nothoyo.conf"

# The tests that need nothing but this Mac: no Wine, no Steam and no network. conf.sh needs
# NotProton's source in Reference/NotProton, and shellcheck runs if it's installed.
TESTS := steam hypstore games sync dx12 hosts update prelaunch install

test:
	@for t in $(TESTS); do sh tests/$$t.sh || exit 1; done
	@if [ -d Reference/NotProton ]; then sh tests/conf.sh Reference/NotProton; fi
	@$(CC) $(CFLAGS) -Werror -fsyntax-only src/launcher/*.c src/hook/*.c src/common/*.c tests/fake_hoyo.c tests/unit.c
	@clang -Wall -Wextra -Werror -fsyntax-only src/steam/*.c
	@echo "==> warnings: none"
	@if command -v shellcheck > /dev/null; then shellcheck -s sh tools/nothoyo install.sh tests/*.sh && echo "==> shellcheck: clean"; fi

# The fake HoYoPlay and the unit tests under Wine, and the video playback fix against the
# runner's GStreamer. RUNNER is a runner's CrossOver folder, NotProton's newest by default.
RUNNER ?=

test-wine:
	NOTHOYO_RUNNER="$(RUNNER)" sh tests/run.sh
	NOTHOYO_RUNNER="$(RUNNER)" sh tests/gst.sh

clean:
	rm -rf $(BUILD)

.PHONY: all dist install uninstall clean test test-wine
