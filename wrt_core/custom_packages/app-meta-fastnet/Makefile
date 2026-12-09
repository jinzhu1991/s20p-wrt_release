include $(TOPDIR)/rules.mk

PKG_NAME:=app-meta-fastnet
PKG_VERSION:=0.8.10
PKG_RELEASE:=23
PKGARCH:=all

include $(INCLUDE_DIR)/package.mk

define Package/app-meta-fastnet
	SECTION:=utils
	CATEGORY:=Utilities
	TITLE:=FastNet app metadata (QuickStart/software center)
	PKGARCH:=all
endef

define Package/app-meta-fastnet/description
  Metadata package so QuickStart and the software center see FastNet as
  installed. The FastNet binary, LuCI page and card are shipped by the
  S20P files overlay.
endef

define Build/Compile
endef

define Package/app-meta-fastnet/install
	$(INSTALL_DIR) $(1)/lib/apk/meta
	$(INSTALL_DATA) ./files/fastnet.json $(1)/lib/apk/meta/fastnet.json
endef

$(eval $(call BuildPackage,$(PKG_NAME)))
