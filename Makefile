# OpenWrt 24.10 port for Palo Alto Networks PA-200
# Repository: https://github.com/ph7ti/port_openwrt_to_pa200
# License: MIT

SHELL := /usr/bin/env bash
DEV ?=
BIN_DIR ?= release
RAM ?=

.PHONY: help build menuconfig release flash tftp-installer usb-prep check-deps

help:
	@echo "OpenWrt 24.10 for Palo Alto Networks PA-200"
	@echo ""
	@echo "Targets:"
	@echo "  make build [RAM=4|8|auto]       Clone OpenWrt 24.10, apply PA-200 port, and compile"
	@echo "  make menuconfig [RAM=4|8|auto]  Open menuconfig to customize packages before building"
	@echo "  make tftp-installer             Build lightweight ~16 MiB TFTP live installer ELF"
	@echo "  make release                    Collect compiled binaries and SHA256SUMS into ./release/"
	@echo "  make flash DEV=/dev/sdX [RAM=4|8|auto]  Partition & flash target SATA SSD (requires sudo)"
	@echo "  make usb-prep DEV=/dev/sdX [AUTO=1]     Prepare USB drive for TFTP install / USB upgrade"
	@echo "  make check-deps                 Verify required Linux host build dependencies"
	@echo ""
	@echo "Notes:"
	@echo "  If RAM is omitted, scripts prompt interactively and default to 4 GB (stock PA-200)."

check-deps:
	@./scripts/build_openwrt_pa200.sh --check-deps

build:
	@./scripts/build_openwrt_pa200.sh $(if $(RAM),--ram $(RAM),)

menuconfig:
	@./scripts/build_openwrt_pa200.sh --menuconfig $(if $(RAM),--ram $(RAM),)

release:
	@./scripts/build_openwrt_pa200.sh --package-release

tftp-installer:
	@./scripts/build_tftp_installer.sh

usb-prep:
	@if [ -z "$(DEV)" ]; then \
		echo "ERROR: Specify target USB device, e.g.: sudo make usb-prep DEV=/dev/sdb"; \
		exit 1; \
	fi
	@./scripts/prepare_pa200_usb.sh "$(DEV)" "$(BIN_DIR)" $(if $(AUTO),--auto-flash,)

flash:
	@if [ -z "$(DEV)" ]; then \
		echo "ERROR: Specify target block device, e.g.: sudo make flash DEV=/dev/sdb"; \
		exit 1; \
	fi
	@./scripts/flash_pa200_ssd.sh "$(DEV)" "$(BIN_DIR)" $(if $(RAM),--ram $(RAM),)
