CC      := x86_64-w64-mingw32-gcc
CFLAGS  := -O2 -Wall -Wextra -municode -DUNICODE -D_UNICODE -DPSAPI_VERSION=2 -Isrc/common
LDFLAGS := -s -static-libgcc

BUILD   := build
COMMON  := src/common/cmdline.c src/common/games.c src/common/log.c src/common/paths.c

PLUGINS     := $(HOME)/Library/Application Support/notproton/plugins
INSTALL_DIR := $(PLUGINS)/nothoyo
PATCH_DIR ?=

all: $(BUILD)/nothoyo.exe $(BUILD)/nothoyo_hook.dll $(BUILD)/nothoyo-gi-fps.exe $(BUILD)/nothoyo-steam

$(BUILD)/nothoyo.exe: src/launcher/*.c src/common/*.c src/common/*.h | $(BUILD)
	$(CC) $(CFLAGS) -mwindows -o $@ src/launcher/*.c $(COMMON) -lshell32 $(LDFLAGS)

$(BUILD)/nothoyo_hook.dll: src/hook/*.c src/common/*.c src/common/*.h | $(BUILD)
	$(CC) $(CFLAGS) -shared -o $@ src/hook/*.c $(COMMON) $(LDFLAGS)

$(BUILD)/nothoyo-gi-fps.exe: src/fps/*.c src/common/*.c src/common/*.h | $(BUILD)
	$(CC) $(CFLAGS) -mwindows -o $@ src/fps/*.c $(COMMON) $(LDFLAGS)

# The Steam helper runs on the Mac, on either kind of chip, for the installer and the scripts.
$(BUILD)/nothoyo-steam: src/steam/nothoyo-steam.c | $(BUILD)
	clang -O2 -Wall -Wextra -arch arm64 -arch x86_64 -mmacosx-version-min=13.0 -o $@ $<

$(BUILD):
	mkdir -p $@

# The release: NotHoyo.zip and install.sh, both for a GitHub release. The installer fetches
# the patch from its own release.
DIST := $(BUILD)/dist/NotHoyo

dist: all
	rm -rf $(BUILD)/dist
	mkdir -p "$(DIST)/plugins/nothoyo"
	cp $(BUILD)/nothoyo.exe $(BUILD)/nothoyo_hook.dll $(BUILD)/nothoyo-gi-fps.exe $(BUILD)/nothoyo-steam \
	   tools/nothoyo-dev-wrap tools/nothoyo-hosts tools/nothoyo-open tools/nothoyo-protect \
	   tools/nothoyo-sync tools/nothoyo-update VERSION "$(DIST)/plugins/nothoyo/"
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

clean:
	rm -rf $(BUILD)

.PHONY: all dist install uninstall clean
