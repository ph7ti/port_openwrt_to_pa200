# SPDX-License-Identifier: MIT
# Copyright (C) 2026 PA-200 OpenWrt Project

include $(TOPDIR)/rules.mk

LUCI_TITLE:=Material Dark Theme (PA-200 Edition)
LUCI_DESCRIPTION:=Dark mode variant of the LuCI Material theme with high-contrast surfaces, inputs, tables, and sidebar styling.
LUCI_DEPENDS:=+luci-theme-material
LUCI_PKGARCH:=all

PKG_VERSION:=4.1.0
PKG_RELEASE:=1
PKG_LICENSE:=Apache-2.0
PKG_MAINTAINER:=PA-200 OpenWrt Contributors

define Package/luci-theme-material-dark/postrm
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] || {
	uci -q delete luci.themes.MaterialDark
	uci commit luci
}
endef

include $(TOPDIR)/feeds/luci/luci.mk

# call BuildPackage - OpenWrt buildroot signature
