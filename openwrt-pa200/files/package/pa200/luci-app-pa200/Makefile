# SPDX-License-Identifier: MIT
# Copyright (C) 2026 PA-200 OpenWrt Project

include $(TOPDIR)/rules.mk

LUCI_TITLE:=Palo Alto PA-200 Hardware & NGFW/SOC Dashboard
LUCI_DESCRIPTION:=Unified LuCI dashboard for Palo Alto Networks PA-200 hardware telemetry (dual-fan control, W83792G/jc42 thermals, ECC EDAC, CPLD front-panel LEDs) and NGFW/SOC live visibility (Snort 3, CrowdSec, Netifyd DPI, addrwatch, FRR, strongSwan).
LUCI_DEPENDS:=+luci-base +rpcd-mod-ucode
LUCI_PKGARCH:=all

PKG_VERSION:=5.3.0
PKG_RELEASE:=1
PKG_LICENSE:=MIT
PKG_MAINTAINER:=PA-200 OpenWrt Contributors

include $(TOPDIR)/feeds/luci/luci.mk

# call BuildPackage - OpenWrt buildroot signature
