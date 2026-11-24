CC      := x86_64-w64-mingw32-gcc
CFLAGS  := -O2 -Wall -Wextra -municode -DUNICODE -D_UNICODE -DPSAPI_VERSION=2 -Isrc/common
LDFLAGS := -s -static-libgcc

BUILD   := build
COMMON  := src/common/cmdline.c src/common/games.c src/common/log.c src/common/paths.c

PLUGINS     := $(HOME)/Library/Application Support/notproton/plugins
INSTALL_DIR := $(PLUGINS)/nothoyo
PATCH_DIR ?= Reference/Patch

all: $(BUILD)/nothoyo.exe $(BUILD)/nothoyo_hook.dll

$(BUILD)/nothoyo.exe: src/launcher/*.c src/common/*.c src/common/*.h | $(BUILD)
	$(CC) $(CFLAGS) -mwindows -o $@ src/launcher/*.c $(COMMON) -lshell32 $(LDFLAGS)

$(BUILD)/nothoyo_hook.dll: src/hook/*.c src/common/*.c src/common/*.h | $(BUILD)
	$(CC) $(CFLAGS) -shared -o $@ src/hook/*.c $(COMMON) $(LDFLAGS)

$(BUILD):
	mkdir -p $@

install: all
	@test -f "$(PATCH_DIR)/jadeite.exe" || { echo "The patcher isn't in $(PATCH_DIR), set PATCH_DIR"; exit 1; }
	mkdir -p "$(INSTALL_DIR)/patch"
	cp $(BUILD)/nothoyo.exe $(BUILD)/nothoyo_hook.dll "$(INSTALL_DIR)/"
	cp "$(PATCH_DIR)"/jadeite.exe "$(PATCH_DIR)"/launcher_payload.dll "$(PATCH_DIR)"/game_payload.dll "$(INSTALL_DIR)/patch/"
	cp tools/nothoyo-dev-wrap "$(INSTALL_DIR)/"

# Today's NotProton refuses this record (no launcher field yet), so it's kept out of install.
install-conf:
	cp plugin/nothoyo.conf "$(PLUGINS)/nothoyo.conf"

uninstall:
	rm -rf "$(INSTALL_DIR)" "$(PLUGINS)/nothoyo.conf"

clean:
	rm -rf $(BUILD)

.PHONY: all install install-conf uninstall clean
