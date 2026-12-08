#!/bin/sh
# Stamp our release identity into the image overlay before build.sh copies it.
# Usage: stamp-release.sh [DEVICE]   (env: S20P_VERSION, S20P_BUILD_DATE,
#                                     S20P_GIT_COMMIT)
set -e

ROOT=$(cd "$(dirname "$0")/.." && pwd)      # wrt_core
REPO=$(cd "$ROOT/.." && pwd)                 # repo root
DEV=${1:-S20P-WIFI-YES}
VER=${S20P_VERSION:-v1.1.0}
DATE=${S20P_BUILD_DATE:-$(date '+%Y-%m-%d %H:%M:%S %Z')}
DAY=${S20P_BUILD_DAY:-$(date '+%Y%m%d')}
COMMIT=${S20P_GIT_COMMIT:-$(git -C "$REPO" rev-parse --short HEAD 2>/dev/null || echo unknown)}
REV=${VER#v}
EPOCH=${S20P_BUILD_EPOCH:-$(date +%s)}
DESC="S20P $VER ($DATE, git $COMMIT)"
TS_VER=${S20P_TAILSCALE:-1.104.6}
FRP_VER=${S20P_FRPS:-0.70.1}
DDNS_VER=${S20P_DDNS:-2.8.7}
DIR="$ROOT/files/$DEV/etc"
LIBDIR="$ROOT/files/$DEV/usr/lib"

mkdir -p "$DIR" "$LIBDIR"

cat >"$DIR/openwrt_release" <<EOF
DISTRIB_ID='ImmortalWRT'
DISTRIB_RELEASE='S20P-$VER'
DISTRIB_REVISION='r$REV-$DAY'
DISTRIB_TARGET='mediatek/filogic'
DISTRIB_ARCH='aarch64_cortex-a53'
DISTRIB_DESCRIPTION='$DESC'
DISTRIB_TAINTS='no-all busybox'
EOF

cat >"$DIR/os-release" <<EOF
NAME="ImmortalWRT"
VERSION="S20P-$VER"
ID="immortalwrt"
ID_LIKE="openwrt"
PRETTY_NAME="$DESC"
VERSION_ID="$VER"
HOME_URL="https://immortalwrt.org/"
BUG_URL="https://github.com/immortalwrt/immortalwrt/issues"
SUPPORT_URL="https://github.com/immortalwrt/immortalwrt/discussions"
FIRMWARE_URL="https://downloads.immortalwrt.org/"
BUILD_ID="r$REV-$DAY"
OPENWRT_BOARD="mediatek/filogic"
OPENWRT_ARCH="aarch64_cortex-a53"
OPENWRT_TAINTS="no-all busybox"
OPENWRT_DEVICE_MANUFACTURER="ImmortalWRT"
OPENWRT_DEVICE_MANUFACTURER_URL="https://immortalwrt.org/"
OPENWRT_DEVICE_PRODUCT="Generic"
OPENWRT_DEVICE_REVISION="v0"
OPENWRT_RELEASE="$DESC"
OPENWRT_BUILD_DATE="$EPOCH"
EOF

cp "$DIR/os-release" "$LIBDIR/os-release"

cat >"$DIR/s20p-release" <<EOF
VERSION='$VER'
BUILD_DATE='$DATE'
BUILD_EPOCH='$EPOCH'
GIT_COMMIT='$COMMIT'
UPSTREAM_PIN='28009224876232b35ce495aca19c4cc61f50072c'
TAILSCALE='$TS_VER'
FRPS='$FRP_VER'
DDNS='$DDNS_VER'
FEEDS_PINNED='yes'
EOF

echo "Stamped S20P $VER ($DATE, git $COMMIT) -> $DIR"
