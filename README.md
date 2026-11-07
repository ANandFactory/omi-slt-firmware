# Omi CV1 SLT Firmware

System-Level Test firmware for the Omi CV1 nRF5340 wearable.
Tests audio path end-to-end with Opus codec: mic→SD, mic→BLE, SD→BLE.

## Quick Start

```bash
# 1. Install NCS v2.9.0 (one-time)
# Follow: https://docs.nordicsemi.com/bundle/ncs-latest/page/nrf/installation.html
# Default location: ~/ncs/v2.9.0

# 2. Place BSP alongside this directory
#    (already done if you extracted the source archive)
ls ../omi-cv1-bsp/boards/omi   # should exist

# 3. Build
make build

# 4. Flash (connect J-Link to Omi board)
make flash

# 5. Run tests
make test

# Or do it all at once:
make all
```

If NCS is installed elsewhere:
```bash
make build NCS_DIR=/path/to/ncs/v2.9.0
```

## Prerequisites

| Tool | Version | Notes |
|------|---------|-------|
| **nRF Connect SDK** | **v2.9.0** | [Install guide](https://docs.nordicsemi.com/bundle/ncs-latest/page/nrf/installation.html) |
| **Zephyr SDK** | **0.16.8** | [Download](https://github.com/zephyrproject-rtos/sdk-ng/releases/tag/v0.16.8) → extract → run `setup.sh` |
| west, cmake, ninja, dtc | any | Installed with NCS |
| python3 | 3.10+ | Required by NCS build system |
| **nRF Command Line Tools** | any | [Download](https://www.nordicsemi.com/Products/Development-tools/nrf-command-line-tools/download) (includes nrfjprog) |
| **J-Link** | **>= 8.80** | [Download](https://www.segger.com/downloads/jlink/) |
| Serial terminal | any | picocom (Linux/macOS), PuTTY (Windows) — set `UART_TERM=<name>` |

Run `make doctor` to verify your environment.

## Daily Workflow

```
  edit src/     →     make build     →     make flash     →     make test
     ↑                                                              │
     └──────────────── fix & iterate ───────────────────────────────┘
```

```bash
make build              # incremental ~10s, clean ~60s
make flash              # programs both APP + NET cores
make test               # mic→SD recording (default path)
make test-all           # all 3 audio paths
make monitor            # interactive UART shell (manual commands)
make all                # build + flash + test in one shot
```

## Audio Path Tests

| Target | Command | What it tests |
|--------|---------|---------------|
| `make test-mic-sd` | `slt mic_to_sd 5` | PDM mic → Opus encode → SD card write |
| `make test-mic-ble` | `slt mic_to_ble 5` | PDM mic → Opus encode → BLE NUS stream |
| `make test-sd-ble` | `slt sd_to_ble` | SD card read → BLE NUS playback |
| `make test-all` | all 3 above | Full audio path validation |

## Shell Commands

Connect via `make monitor` (230400 baud). Type `help` for all commands.

| Command | What it does |
|---------|-------------|
| `slt mic_to_sd <seconds>` | Record mic → Opus → SD card |
| `slt mic_to_ble <seconds>` | Stream mic → Opus → BLE NUS |
| `slt sd_to_ble` | Play back SD recording over BLE |
| `sd mount` | Mount SD card |
| `sd ls` | List SD card files |

## Test Output Format

```
SLT_START|mic_to_sd
SLT_PROGRESS|mic_to_sd|recording 5 seconds
RESULT|slt_mic_to_sd|PASS|frames=250|bytes=8000|crc=0xABCD1234|expected=250
SLT_END|mic_to_sd
```

## Multiple J-Links

```bash
make info                       # shows connected J-Link serial numbers
make flash SERIAL=69730329      # flash specific probe
make test SERIAL=69730329       # test specific device
```

## Windows / Cross-Platform Notes

UART auto-detect works on macOS and Linux. On Windows, set the port explicitly:

```bash
make test UART_DEV=COM3
make monitor UART_DEV=COM3 UART_TERM=putty
```

## Project Structure

```
omi-slt-firmware/               ← this repo (west manifest + app source)
├── west.yml                    # pulls NCS v2.9.0 + omi-cv1-bsp
├── Makefile                    # build / flash / test / monitor
├── CMakeLists.txt              # Zephyr project
├── prj.conf                    # Kconfig (BLE, Opus, SD, mic)
├── Kconfig                     # custom options (Opus enable)
├── Kconfig.sysbuild            # NET core: ipc_radio + hci_ipc
├── sysbuild.conf               # MCUboot=n
├── app.overlay                 # UART 230400 baud
├── pm_static.yml               # partition map (no MCUboot)
├── sysbuild/
│   ├── ipc_radio.conf          # NET core BLE HCI config
│   └── mcuboot.conf            # MCUboot overlay
└── src/
    ├── main.c                  # shell init, BLE setup
    ├── slt.c                   # audio path tests (mic→SD, mic→BLE, SD→BLE)
    └── shell_sd.c              # SD card mount/ls commands
```

omi-slt/                        ← workspace root
├── .west/                      # west metadata
├── app/                        ← this repo (you work here)
├── modules/
│   └── omi-cv1-bsp/            # board definition (auto-fetched)
├── nrf/                        # NCS v2.9.0 (auto-fetched)
├── zephyr/                     # Zephyr RTOS (auto-fetched)
├── bootloader/                 # MCUboot (auto-fetched)
└── ...                         # other NCS modules
```

## Submitting Changes

```bash
# Make your changes, commit with git
git add -A && git commit -m "fix: describe your change"

# Submit patches via the CLI
omi-slt patch
```
