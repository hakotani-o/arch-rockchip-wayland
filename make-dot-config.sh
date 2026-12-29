#!/bin/bash
set -eE

patch -p1 -i /aa.txt || true
patch -p1 -i /bb.txt || true
patch -p1 -i /cc.txt || true
patch -p1 -i /hym8563.patch
#patch -p1 -i /gpu-devfreq.patch

# TAMESI
sed -i 's/INSTALL_DTBS_PATH="${pkgdir}\/boot\/dtbs"/INSTALL_DTBS_PATH="${pkgdir}\/boot\/dtbs\/$kernver"/' ../../PKGBUILD
sed -i '/conflicts=/d' ../../PKGBUILD 
sed -i 's/echo "Installing modules..."/mv "${pkgdir}\/boot\/Image.gz" "${pkgdir}\/boot\/vmlinuz-${kernver}"\n  rm "${pkgdir}\/boot\/Image" \n\n\n echo "Installing modules..."/' ../../PKGBUILD
#sed -i 's/unset LDFLAGS/unset LDFLAGS\n export KCFLAGS="-mcpu=cortex-a76.cortex-a55+crypto+dotprod+nosve -fno-plt" \n/' ../../PKGBUILD
sed -i 's/unset LDFLAGS/unset LDFLAGS\n export KCFLAGS=" -O3 -mcpu=cortex-a76.cortex-a55+crypto+dotprod+nosve -fno-plt" \n export MAKEFLAGS="V=1"\n/' ../../PKGBUILD

# wget https://raw.githubusercontent.com/armbian/build/refs/heads/main/patch/kernel/archive/rockchip64-7.4/rk3588-1234-arm64-dts-rockchip-add-HDMI-RX-audio-on-RK3588.patch
# wget https://raw.githubusercontent.com/armbian/build/refs/heads/main/patch/kernel/archive/rockchip64-7.4/rk3588-1235-media-synopsys-hdmirx-reset-audio-on-enable.patch

# patch -p1 -i rk3588-1234-arm64-dts-rockchip-add-HDMI-RX-audio-on-RK3588.patch
# patch -p1 -i rk3588-1235-media-synopsys-hdmirx-reset-audio-on-enable.patch

#make defconfig
cat ../../config > config

cp /ai-config.sh .
./ai-config.sh
cp config ~/ai_config


  ./scripts/kconfig/merge_config.sh -m config /home/builder/my-add.txt
  ./scripts/config --set-val DEBUG_INFO_NONE y
  ./scripts/config --disable DEBUG_INFO_DWARF_TOOLCHAIN_DEFAULT
  ./scripts/config --disable DEBUG_INFO_DWARF4
  ./scripts/config --disable DEBUG_INFO_DWARF5

  make olddefconfig
  

  sed -i 's/CONFIG_LOCALVERSION="-ARCH"/CONFIG_LOCALVERSION=""/' .config
  cp .config ../../config
  cp .config ../config
  sudo cp .config /Config-chg
  make prepare

