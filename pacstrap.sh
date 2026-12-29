#!/bin/bash
set -eE

sudo pacman-key --init
sudo cp -a keyrings /usr/share/pacman
sudo pacman-key --populate archlinuxarm
sudo pacman -Syyu

sudo rm -rf ./mnt && sudo mkdir ./mnt
sudo pacstrap ./mnt base vim sudo 

sudo pacman -S --noconfirm --root ./mnt \
    lightdm lightdm-gtk-greeter labwc pcmanfm-qt qt6-wayland \
    waybar qterminal vi xfce4 xfce4-goodies xdg-desktop-portal-wlr \
    networkmanager network-manager-applet ttf-dejavu noto-fonts-cjk \
    pipewire-pulse alsa-utils pavucontrol zenity cloud-guest-utils \
    e2fsprogs gvfs udisks2 \
    mkinitcpio linux-firmware util-linux python-secretstorage \
    xorg-xwayland ttf-font-awesome otf-font-awesome ttf-nerd-fonts-symbols \
    adwaita-icon-theme hicolor-icon-theme oxygen-icons \
    awesome-terminal-fonts ttf-nerd-fonts-symbols grim slurp fcitx5 fcitx5-mozc 

#    lxqt-wayland-session lxqt-config lxqt-notificationd  lxqt-policykit lxqt-runner lxqt-session 

#[ LXqt +labwc ]
# sudo pacman -S --noconfirm --root ./mnt \
#    sddm labwc pcmanfm-qt qt6-wayland xorg-xwayland xdg-desktop-portal-wlr \
#    lxqt-wayland-session lxqt-config lxqt-notificationd lxqt-policykit \
#    lxqt-runner lxqt-session lxqt-admin \
#    waybar qterminal vi firefox thunderbird chromium \
#    networkmanager network-manager-applet ttf-dejavu noto-fonts-cjk \
#    pipewire-pulse alsa-utils pavucontrol zenity cloud-guest-utils \
#    e2fsprogs gvfs udisks2 vulkan-tools \
#    mkinitcpio linux-firmware util-linux \
#    awesome-terminal-fonts ttf-nerd-fonts-symbols grim slurp fcitx5 fcitx5-mozc

# fonts-nerd-symbols fonts-font-awesome 
#    xfce4 xfce4-goodies 
#    swaylock swayidle



# kernel (カスタムカーネルパッケージの流し込み)
yes | sudo pacman -U --root ./mnt /linux-aarch64-rockchip-7.4*-rockchip-7.4*-aarch64.pkg.tar.*
yes | sudo pacman -U --root ./mnt /linux-aarch64-rockchip-7.4*-rockchip-headers-7.4*-aarch64.pkg.tar.*

# u-boot-update
sudo tar zxvf /u-boot-menu-4.2.4.tar.gz -C ./mnt/
mkdir -p ./mnt/usr/share/u-boot-menu/conf.d
	cat << 'EOF' > ./mnt/usr/share/u-boot-menu/conf.d/archlinux.conf
	U_BOOT_UPDATE="true"
	U_BOOT_PROMPT="1"
	U_BOOT_PARAMETERS="$(cat /etc/kernel/cmdline)"
	U_BOOT_TIMEOUT="20" 
EOF
echo "rootwait rw console=ttyS2,1500000 console=tty1" > ./mnt/etc/kernel/cmdline

echo "ELECTRON_OZONE_PLATFORM_HINT=wayland" >> ./mnt/etc/environment
#echo "QT_QPA_PLATFORM=wayland" >> ./mnt/etc/environment
#echo "XDG_CURRENT_DESKTOP=labwc" >> ./mnt/etc/environment
echo "XDG_SESSION_TYPE=wayland" >> ./mnt/etc/environment

sudo groupadd autologin
sudo ./ai-wayland.sh

kernel_version=$( ls ./mnt/boot/vmlinuz*| sed 's/vmlinuz-/ /'| sed 's/-aarch64-rockchip//' | awk '{ print $2 }' )
echo "kernel_version=$kernel_version" > /kernel_version
# キャッシュクリア
yes | sudo pacman -Scc --root ./mnt 

#sudo sed -i '$a NoDisplay=true' ./mnt/usr/share/xsessions/xfce.desktop
#sudo sed -i '$a NoDisplay=true' ./mnt/usr/share/xsessions/lxqt.desktop
#sudo sed -i '$a NoDisplay=true' ./mnt//usr/share/wayland-sessions/lxqt-wayland.desktop

cd mnt && sudo bsdtar -zcf /Arch-linux.rootfs.tar.gz --xattrs ./*
cd ..

