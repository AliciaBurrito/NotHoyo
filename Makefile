CC      := x86_64-w64-mingw32-gcc
CFLAGS  := -O2 -Wall -Wextra -municode -DUNICODE -D_UNICODE -DPSAPI_VERSION=2 -Isrc/common
LDFLAGS := -s -static-libgcc
DDK_INCLUDE := $(shell $(CC) -print-sysroot)/$(patsubst %-gcc,%,$(notdir $(CC)))/include/ddk

BUILD   := build
COMMON  := src/common/cmdline.c src/common/games.c src/common/log.c src/common/paths.c

PLUGINS     := $(HOME)/Library/Application Support/notproton/plugins
INSTALL_DIR := $(PLUGINS)/nothoyo
PATCH_DIR ?=

all: $(BUILD)/nothoyo.exe $(BUILD)/nothoyo_hook.dll $(BUILD)/nothoyo-steam $(BUILD)/HoYoKProtect.sys

$(BUILD)/nothoyo.exe: src/launcher/*.c src/common/*.c src/common/*.h | $(BUILD)
	$(CC) $(CFLAGS) -mwindows -o $@ src/launcher/*.c $(COMMON) -lshell32 $(LDFLAGS)

$(BUILD)/nothoyo_hook.dll: src/hook/*.c src/common/*.c src/common/*.h | $(BUILD)
	$(CC) $(CFLAGS) -shared -o $@ src/hook/*.c $(COMMON) $(LDFLAGS)

$(BUILD)/HoYoKProtect.sys: src/stub/protect_stub.c | $(BUILD)
	$(CC) -O2 -Wall -Wextra -isystem $(DDK_INCLUDE) -shared -nostdlib -o $@ $< \
		-Wl,--subsystem,native -Wl,--entry,DriverEntry -lntoskrnl -s

# The installer's Steam helper runs on the Mac, on either kind of chip.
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
	cp $(BUILD)/nothoyo.exe $(BUILD)/nothoyo_hook.dll $(BUILD)/HoYoKProtect.sys \
	   tools/nothoyo-dev-wrap tools/nothoyo-hosts tools/nothoyo-update tools/nothoyo-protect \
	   VERSION "$(DIST)/plugins/nothoyo/"
	cp plugin/nothoyo.conf "$(DIST)/plugins/"
	cp install.sh $(BUILD)/nothoyo-steam "$(DIST)/"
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
