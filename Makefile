# Omi CV1 SLT Firmware
#
# First time:   make doctor      (check everything is ready)
# Daily:        make build       (incremental ~10s, clean ~60s)
#               make flash       (programs both cores)
#               make test        (runs mic_to_sd, prints PASS/FAIL)
#               make all         (build + flash + test)
#
# Prerequisites:
#   - nRF Connect SDK (NCS) v2.9.0 installed (set NCS_DIR if not at ~/ncs/v2.9.0)
#   - omi-cv1-bsp alongside this directory   (set BSP_DIR if not at ../omi-cv1-bsp)
#   - Zephyr SDK 0.16.8, cmake, ninja, dtc, python3
#
# Works on macOS, Linux, Windows (via MSYS2/WSL/Git Bash).

# ─── Pinned versions (affect firmware binary — doctor enforces) ───────

NCS_VERSION     := v2.9.0
SDK_VERSION     := 0.16.8
JLINK_VERSION   := 8.80

# ─── Config ───────────────────────────────────────────────────────────

BOARD       := omi/nrf5340/cpuapp
BUILD_DIR   := build
APP_HEX     := $(BUILD_DIR)/merged.hex
NET_HEX     := $(BUILD_DIR)/merged_CPUNET.hex
APP_ELF     := $(BUILD_DIR)/app/zephyr/zephyr.elf
CMAKE_EXTRA := -DCMAKE_POLICY_VERSION_MINIMUM=3.5
UART_BAUD   := 230400
LOG_DIR     := logs

# NCS SDK and BSP paths — override if installed elsewhere
NCS_DIR     ?= $(HOME)/ncs/$(NCS_VERSION)
BSP_DIR     ?= $(abspath ../omi-cv1-bsp)

SERIAL      ?=
NRFJPROG    := nrfjprog -f NRF53 $(if $(SERIAL),--snr $(SERIAL),)

# UART auto-detect: macOS → /dev/cu.usbmodem*, Linux → /dev/ttyACM*
# Windows: set UART_DEV=COM3 (or whichever port)
UART_DEV    ?= $(or \
    $(shell ls /dev/cu.usbmodem*1 2>/dev/null | head -1),\
    $(shell ls /dev/ttyACM0 2>/dev/null | head -1))

TIMESTAMP   := $(shell date +%Y%m%d-%H%M%S 2>/dev/null || echo unknown)
GREEN       := \033[32m
RED         := \033[31m
YELLOW      := \033[33m
CYAN        := \033[36m
BOLD        := \033[1m
RESET       := \033[0m
OK          := $(GREEN)✓$(RESET)
FAIL        := $(RED)✗$(RESET)
WARN        := $(YELLOW)!$(RESET)

.PHONY: doctor setup build rebuild flash flash-app flash-net test \
        test-mic-sd test-mic-ble test-sd-ble test-all \
        monitor recover reset erase size clean all help mirror

# ─── Doctor ───────────────────────────────────────────────────────────

doctor:
	@ERRORS=0; \
	echo ""; \
	echo "$(BOLD)  Toolchain$(RESET)"; \
	echo "  ──────────────────────────────────────"; \
	if command -v west >/dev/null 2>&1; then \
		echo "  $(OK) west: $$(west --version 2>/dev/null | head -1)"; \
	else \
		echo "  $(FAIL) west: not found — pip3 install west"; ERRORS=$$((ERRORS+1)); \
	fi; \
	if command -v cmake >/dev/null 2>&1; then \
		echo "  $(OK) cmake: $$(cmake --version 2>/dev/null | head -1)"; \
	else \
		echo "  $(FAIL) cmake: not found"; ERRORS=$$((ERRORS+1)); \
	fi; \
	if command -v ninja >/dev/null 2>&1; then \
		echo "  $(OK) ninja: $$(ninja --version 2>/dev/null)"; \
	else \
		echo "  $(FAIL) ninja: not found"; ERRORS=$$((ERRORS+1)); \
	fi; \
	if command -v dtc >/dev/null 2>&1; then \
		echo "  $(OK) dtc: $$(dtc --version 2>/dev/null | head -1)"; \
	else \
		echo "  $(FAIL) dtc: not found"; ERRORS=$$((ERRORS+1)); \
	fi; \
	if command -v python3 >/dev/null 2>&1; then \
		echo "  $(OK) python3: $$(python3 --version 2>/dev/null)"; \
	else \
		echo "  $(FAIL) python3: not found"; ERRORS=$$((ERRORS+1)); \
	fi; \
	echo ""; \
	echo "$(BOLD)  Zephyr SDK (pinned: $(SDK_VERSION))$(RESET)"; \
	echo "  ──────────────────────────────────────"; \
	SDK_FOUND=0; \
	for D in "$(HOME)/zephyr-sdk-$(SDK_VERSION)" "$(HOME)/.local/zephyr-sdk-$(SDK_VERSION)" "/opt/zephyr-sdk-$(SDK_VERSION)" "C:/zephyr-sdk-$(SDK_VERSION)"; do \
		if [ -d "$$D" ]; then \
			echo "  $(OK) SDK $(SDK_VERSION): $$D"; SDK_FOUND=1; \
			if [ -x "$$D/arm-zephyr-eabi/bin/arm-zephyr-eabi-gcc" ]; then \
				echo "  $(OK) arm-zephyr-eabi-gcc: present"; \
			else \
				echo "  $(FAIL) arm-zephyr-eabi-gcc: missing — re-run setup.sh in SDK dir"; ERRORS=$$((ERRORS+1)); \
			fi; \
			break; \
		fi; \
	done; \
	if [ "$$SDK_FOUND" -eq 0 ]; then \
		echo "  $(FAIL) SDK $(SDK_VERSION): not found"; \
		echo "       Download: https://github.com/zephyrproject-rtos/sdk-ng/releases/tag/v$(SDK_VERSION)"; \
		ERRORS=$$((ERRORS+1)); \
	fi; \
	echo ""; \
	echo "$(BOLD)  NCS (pinned: $(NCS_VERSION))$(RESET)"; \
	echo "  ──────────────────────────────────────"; \
	if [ -d "$(NCS_DIR)" ]; then \
		echo "  $(OK) NCS_DIR: $(NCS_DIR)"; \
		if [ -d "$(NCS_DIR)/nrf" ]; then \
			NCS_TAG=$$(cd "$(NCS_DIR)/nrf" 2>/dev/null && git describe --tags --exact-match 2>/dev/null || echo "unknown"); \
			if echo "$$NCS_TAG" | grep -q "$(NCS_VERSION)"; then \
				echo "  $(OK) nrf (NCS): $$NCS_TAG"; \
			else \
				echo "  $(WARN) nrf (NCS): $$NCS_TAG — expected $(NCS_VERSION)"; \
			fi; \
		else \
			echo "  $(FAIL) nrf not found in NCS_DIR"; ERRORS=$$((ERRORS+1)); \
		fi; \
	else \
		echo "  $(FAIL) NCS_DIR not found: $(NCS_DIR)"; \
		echo "       Install: https://docs.nordicsemi.com/bundle/ncs-$(NCS_VERSION)/page/nrf/installation.html"; \
		echo "       Or set: NCS_DIR=/path/to/ncs/$(NCS_VERSION)"; \
		ERRORS=$$((ERRORS+1)); \
	fi; \
	if [ -d "$(BSP_DIR)/boards/omi" ]; then \
		echo "  $(OK) omi-cv1-bsp: $(BSP_DIR)"; \
	else \
		echo "  $(FAIL) omi-cv1-bsp not found: $(BSP_DIR)"; \
		echo "       Expected alongside this directory as ../omi-cv1-bsp"; \
		ERRORS=$$((ERRORS+1)); \
	fi; \
	echo "$(BOLD)  J-Link (pinned: V$(JLINK_VERSION))$(RESET)"; \
	echo "  ──────────────────────────────────────"; \
	if command -v nrfjprog >/dev/null 2>&1; then \
		echo "  $(OK) nrfjprog: $$(nrfjprog --version 2>/dev/null | head -1)"; \
	else \
		echo "  $(FAIL) nrfjprog: not found — install nRF Command Line Tools"; ERRORS=$$((ERRORS+1)); \
	fi; \
	JL_V=""; \
	if command -v JLinkExe >/dev/null 2>&1; then \
		JL_V=$$(JLinkExe --version 2>/dev/null | grep -oE 'V[0-9]+\.[0-9]+' | head -1 | tr -d 'V'); \
	elif command -v JLink.exe >/dev/null 2>&1; then \
		JL_V=$$(JLink.exe --version 2>/dev/null | grep -oE 'V[0-9]+\.[0-9]+' | head -1 | tr -d 'V'); \
	fi; \
	if [ -n "$$JL_V" ]; then \
		if printf '%s\n%s' "$(JLINK_VERSION)" "$$JL_V" | sort -V | head -1 | grep -qx "$(JLINK_VERSION)"; then \
			echo "  $(OK) J-Link software: V$$JL_V (>= $(JLINK_VERSION))"; \
		else \
			echo "  $(FAIL) J-Link software: V$$JL_V — need >= V$(JLINK_VERSION)"; ERRORS=$$((ERRORS+1)); \
		fi; \
	else \
		echo "  $(FAIL) J-Link software: not found — install SEGGER J-Link"; ERRORS=$$((ERRORS+1)); \
	fi; \
	echo ""; \
	echo "$(BOLD)  Hardware$(RESET)"; \
	echo "  ──────────────────────────────────────"; \
	if command -v nrfjprog >/dev/null 2>&1; then \
		PROBES=$$(nrfjprog --ids 2>/dev/null | grep -c .); \
		if [ "$$PROBES" -gt 0 ]; then \
			echo "  $(OK) J-Link probe: $$PROBES connected"; \
			nrfjprog --ids 2>/dev/null | while read id; do echo "       serial: $$id"; done; \
		else \
			echo "  $(WARN) J-Link probe: none detected"; \
		fi; \
	else \
		echo "  $(WARN) (skipped — nrfjprog not installed)"; \
	fi; \
	if [ -n "$(UART_DEV)" ]; then \
		echo "  $(OK) UART: $(UART_DEV)"; \
	else \
		echo "  $(WARN) UART: not found (set UART_DEV=<port>)"; \
	fi; \
	echo ""; \
	echo "$(BOLD)  Build$(RESET)"; \
	echo "  ──────────────────────────────────────"; \
	if [ -f "$(APP_HEX)" ]; then \
		echo "  $(OK) APP hex: $(APP_HEX)"; \
	else \
		echo "  $(WARN) APP hex: not built — run make build"; \
	fi; \
	if [ -f "$(NET_HEX)" ]; then \
		echo "  $(OK) NET hex: $(NET_HEX)"; \
	else \
		echo "  $(WARN) NET hex: not built — run make build"; \
	fi; \
	echo ""; \
	echo "  ──────────────────────────────────────"; \
	if [ "$$ERRORS" -eq 0 ]; then \
		echo "  $(GREEN)$(BOLD)All checks passed$(RESET)"; \
	else \
		echo "  $(RED)$(BOLD)$$ERRORS error(s) — fix above before building$(RESET)"; \
	fi; \
	echo ""

# ─── Setup (one-time) ────────────────────────────────────────────────

setup:
	@echo "=== Checking prerequisites ==="
	@command -v west  >/dev/null 2>&1 || { echo "$(FAIL) west not found — pip3 install west"; exit 1; }
	@command -v cmake >/dev/null 2>&1 || { echo "$(FAIL) cmake not found"; exit 1; }
	@command -v ninja >/dev/null 2>&1 || { echo "$(FAIL) ninja not found"; exit 1; }
	@command -v dtc   >/dev/null 2>&1 || { echo "$(FAIL) dtc not found"; exit 1; }
	@test -d "$(NCS_DIR)" || { echo "$(FAIL) NCS not found at $(NCS_DIR)"; \
		echo "  Install NCS $(NCS_VERSION) or set NCS_DIR=/path/to/ncs/$(NCS_VERSION)"; exit 1; }
	@test -d "$(BSP_DIR)/boards/omi" || { echo "$(FAIL) BSP not found at $(BSP_DIR)"; \
		echo "  Expected omi-cv1-bsp alongside this directory"; exit 1; }
	@echo ""
	@echo "$(GREEN)=== All prerequisites OK ===$(RESET)"
	@echo "Next: make doctor   (full verification)"
	@echo "      make build    (build firmware)"

# ─── Build ────────────────────────────────────────────────────────────

build:
	cd $(NCS_DIR) && west build -b $(BOARD) $(CURDIR) \
		-d $(CURDIR)/$(BUILD_DIR) \
		-DBOARD_ROOT=$(BSP_DIR) \
		-DNCS_TOOLCHAIN_VERSION=NONE \
		--sysbuild $(CMAKE_EXTRA)
	@echo ""
	@echo "$(GREEN)=== Build complete ===$(RESET)"
	@$(MAKE) --no-print-directory size 2>/dev/null || true

rebuild: clean build

# ─── Size / Memory ───────────────────────────────────────────────────

size:
	@if [ -f "$(APP_ELF)" ]; then \
		arm-zephyr-eabi-size $(APP_ELF) 2>/dev/null || \
		echo "(arm-zephyr-eabi-size not on PATH — add Zephyr SDK to PATH)"; \
	else \
		echo "No build found — run make build"; \
	fi

# ─── Flash ────────────────────────────────────────────────────────────

flash:
	@test -f "$(APP_HEX)" || { echo "$(FAIL) No APP hex — run make build first"; exit 1; }
	@echo "$(CYAN)=== Recovering both cores ===$(RESET)"
	$(NRFJPROG) --coprocessor CP_APPLICATION --recover
	$(NRFJPROG) --coprocessor CP_NETWORK --recover
	$(NRFJPROG) --memwr 0x00FF802C --val 0x50FA50FA
	@echo "$(CYAN)=== Programming APP core ===$(RESET)"
	$(NRFJPROG) --coprocessor CP_APPLICATION --program $(APP_HEX) --sectorerase --verify
	@if [ -f "$(NET_HEX)" ]; then \
		echo "$(CYAN)=== Programming NET core ===$(RESET)"; \
		$(NRFJPROG) --coprocessor CP_NETWORK --program $(NET_HEX) --sectorerase --verify; \
	fi
	$(NRFJPROG) --reset
	@echo "$(GREEN)=== Flash complete ===$(RESET)"

# ─── Test ─────────────────────────────────────────────────────────────
# UART_TERM: any serial terminal that accepts -b <baud> <device>.
# Override for your OS: UART_TERM=putty, UART_TERM="screen", etc.

UART_TERM   ?= picocom

test: test-mic-sd

test-mic-sd:
	@test -n "$(UART_DEV)" || { echo "$(FAIL) No UART device — set UART_DEV=<port>"; exit 1; }
	@command -v $(UART_TERM) >/dev/null 2>&1 || { echo "$(FAIL) $(UART_TERM) not found — install it or set UART_TERM=<your-terminal>"; exit 1; }
	@mkdir -p $(LOG_DIR)
	@echo "=== slt mic_to_sd on $(UART_DEV) ==="
	@printf "slt mic_to_sd 5\r\n" > /tmp/.slt-cmd
	@timeout 60 $(UART_TERM) -b $(UART_BAUD) --noreset --send-cmd "cat /tmp/.slt-cmd" \
		--exit-after 30000 -q $(UART_DEV) 2>/dev/null | \
		tee $(LOG_DIR)/slt-mic-sd-$(TIMESTAMP).log | grep -E "^RESULT|^SLT_"
	@echo ""
	@if grep -q "RESULT|slt_mic_to_sd|PASS" $(LOG_DIR)/slt-mic-sd-$(TIMESTAMP).log 2>/dev/null; then \
		echo "$(GREEN)$(BOLD)RESULT: PASS$(RESET)"; \
	else \
		echo "$(RED)$(BOLD)RESULT: FAIL$(RESET)  (log: $(LOG_DIR)/slt-mic-sd-$(TIMESTAMP).log)"; \
	fi

test-mic-ble:
	@test -n "$(UART_DEV)" || { echo "$(FAIL) No UART device — set UART_DEV=<port>"; exit 1; }
	@command -v $(UART_TERM) >/dev/null 2>&1 || { echo "$(FAIL) $(UART_TERM) not found"; exit 1; }
	@mkdir -p $(LOG_DIR)
	@echo "=== slt mic_to_ble on $(UART_DEV) ==="
	@printf "slt mic_to_ble 5\r\n" > /tmp/.slt-cmd
	@timeout 60 $(UART_TERM) -b $(UART_BAUD) --noreset --send-cmd "cat /tmp/.slt-cmd" \
		--exit-after 30000 -q $(UART_DEV) 2>/dev/null | \
		tee $(LOG_DIR)/slt-mic-ble-$(TIMESTAMP).log | grep -E "^RESULT|^SLT_"
	@echo ""
	@if grep -q "RESULT|slt_mic_to_ble|PASS" $(LOG_DIR)/slt-mic-ble-$(TIMESTAMP).log 2>/dev/null; then \
		echo "$(GREEN)$(BOLD)RESULT: PASS$(RESET)"; \
	else \
		echo "$(RED)$(BOLD)RESULT: FAIL$(RESET)  (log: $(LOG_DIR)/slt-mic-ble-$(TIMESTAMP).log)"; \
	fi

test-sd-ble:
	@test -n "$(UART_DEV)" || { echo "$(FAIL) No UART device — set UART_DEV=<port>"; exit 1; }
	@command -v $(UART_TERM) >/dev/null 2>&1 || { echo "$(FAIL) $(UART_TERM) not found"; exit 1; }
	@mkdir -p $(LOG_DIR)
	@echo "=== slt sd_to_ble on $(UART_DEV) ==="
	@printf "slt sd_to_ble\r\n" > /tmp/.slt-cmd
	@timeout 60 $(UART_TERM) -b $(UART_BAUD) --noreset --send-cmd "cat /tmp/.slt-cmd" \
		--exit-after 30000 -q $(UART_DEV) 2>/dev/null | \
		tee $(LOG_DIR)/slt-sd-ble-$(TIMESTAMP).log | grep -E "^RESULT|^SLT_"
	@echo ""
	@if grep -q "RESULT|slt_sd_to_ble|PASS" $(LOG_DIR)/slt-sd-ble-$(TIMESTAMP).log 2>/dev/null; then \
		echo "$(GREEN)$(BOLD)RESULT: PASS$(RESET)"; \
	else \
		echo "$(RED)$(BOLD)RESULT: FAIL$(RESET)  (log: $(LOG_DIR)/slt-sd-ble-$(TIMESTAMP).log)"; \
	fi

test-all: test-mic-sd test-mic-ble test-sd-ble

# ─── Monitor ──────────────────────────────────────────────────────────

monitor:
	@test -n "$(UART_DEV)" || { echo "$(FAIL) No UART device — set UART_DEV=<port>"; exit 1; }
	@command -v $(UART_TERM) >/dev/null 2>&1 || { echo "$(FAIL) $(UART_TERM) not found"; exit 1; }
	@echo "$(CYAN)$(UART_DEV) @ $(UART_BAUD) baud$(RESET)"
	$(UART_TERM) -b $(UART_BAUD) $(UART_DEV)

# ─── Device control ──────────────────────────────────────────────────

recover:
	$(NRFJPROG) --coprocessor CP_APPLICATION --recover
	$(NRFJPROG) --coprocessor CP_NETWORK --recover
	@echo "$(OK) Both cores recovered (APPROTECT cleared)"

reset:
	$(NRFJPROG) --reset
	@echo "$(OK) Device reset"

erase:
	$(NRFJPROG) --coprocessor CP_APPLICATION --recover --eraseall
	$(NRFJPROG) --coprocessor CP_NETWORK --recover --eraseall
	@echo "$(OK) Both cores erased"

# ─── Utilities ────────────────────────────────────────────────────────

clean:
	rm -rf $(BUILD_DIR)

all: build flash test

help:
	@echo ""
	@echo "$(BOLD)Omi CV1 SLT Firmware$(RESET)"
	@echo ""
	@echo "$(CYAN)Setup$(RESET)"
	@echo "  make doctor             Check all tools, SDK, hardware"
	@echo "  make setup              Fetch NCS + BSP (one-time, ~15 min)"
	@echo ""
	@echo "$(CYAN)Build$(RESET)"
	@echo "  make build              Build firmware (incremental)"
	@echo "  make rebuild            Clean + build"
	@echo "  make size               Show memory usage"
	@echo "  make clean              Remove build directory"
	@echo ""
	@echo "$(CYAN)Flash$(RESET)"
	@echo "  make flash              Flash both cores (APP + NET)"
	@echo "  make flash-app          Flash APP core only"
	@echo "  make flash-net          Flash NET core only"
	@echo "  make flash SERIAL=xxx   Flash specific J-Link probe"
	@echo ""
	@echo "$(CYAN)Test$(RESET)"
	@echo "  make test               Run mic→SD recording (default)"
	@echo "  make test-mic-sd        Mic → SD card recording"
	@echo "  make test-mic-ble       Mic → BLE streaming (Opus)"
	@echo "  make test-sd-ble        SD → BLE playback"
	@echo "  make test-all           Run all 3 audio paths"
	@echo "  make all                Build + flash + test"
	@echo ""
	@echo "$(CYAN)Monitor$(RESET)"
	@echo "  make monitor            Interactive UART shell"
	@echo ""
	@echo "$(CYAN)Device$(RESET)"
	@echo "  make recover            Clear APPROTECT (both cores)"
	@echo "  make reset              Software reset"
	@echo "  make erase              Full chip erase (both cores)"
	@echo ""
	@echo "$(CYAN)Variables$(RESET)"
	@echo "  SERIAL=69730329         Target specific J-Link probe"
	@echo "  UART_DEV=COM3           Override UART device (Windows: COMx)"
	@echo "  UART_TERM=putty         Override serial terminal program"
	@echo ""

# ─── Mirror ──────────────────────────────────────────────────────────

mirror: ## Push to GitHub mirror
	@git remote get-url github >/dev/null 2>&1 || git remote add github https://github.com/ANandFactory/omi-slt-firmware.git
	git push github --all
	git push github --tags
	@echo "✓ Mirrored to github.com/ANandFactory/omi-slt-firmware"
