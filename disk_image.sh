#!/bin/bash
set -eE 
trap 'echo Error: in $0 on line $LINENO' ERR


cleanup_loopdev() {
    local loop="$1"

    sync --file-system
    sync

    sleep 1

    if [ -b "${loop}" ]; then
        for part in "${loop}"p*; do
            if mnt=$(findmnt -n -o target -S "$part"); then
                umount "${mnt}"
            fi
        done
        losetup -d "${loop}"
    fi
}

wait_loopdev() {
    local loop="$1"
    local seconds="$2"

    until test $((seconds--)) -eq 0 -o -b "${loop}"; do sleep 1; done

    ((++seconds))

    ls -l "${loop}" &> /dev/null
}

if [ "$(id -u)" -ne 0 ]; then 
    echo "Please run as root"
    exit 1
fi

export  LC_ALL=C 
export  LC_CTYPE=C
export  LANGUAGE=C
export  LANG=C


# ホスト環境（ビルドを回しているPC）に必要なツール
kernel=$(uname -a|awk '{ print $2 }')

if [ $kernel != "archlinux" ]; then
sudo apt-get update && sudo apt-get -y install uuid-runtime libarchive-tools
else
sudo pacman --noconfirm -S --need util-linux
fi

rootfs="./Arch-linux.rootfs.tar.gz"
rootfs="$(readlink -f "$rootfs")"
if [[ "$(basename "${rootfs}")" != *".rootfs.tar.gz" || ! -e "${rootfs}" ]]; then
    echo "Error: $(basename "${rootfs}") must be a rootfs tarfile"
    exit 1
fi

now=`date +%F`
# Create an empty disk image
img="./Arch-linux-aarch64-$1-$now.img"
size="$(( $(gzip -l "${rootfs}" | awk 'NR==2 {print $2}')   / 1024 / 1024 ))"
truncate -s "$(( size + 3072 ))M" "${img}"

# Create loop device for disk image
loop="$(losetup -f)"
losetup -P "${loop}" "${img}"
disk="${loop}"

# Cleanup loopdev on early exit
trap 'cleanup_loopdev ${loop}' EXIT

# Ensure disk is not mounted
mount_point=/tmp/mnt
umount "${disk}"* 2> /dev/null || true
umount ${mount_point}/* 2> /dev/null || true
mkdir -p ${mount_point}

    # Setup partition table
    dd if=/dev/zero of="${disk}" count=4096 bs=512
    parted --script "${disk}" \
    mklabel gpt \
    mkpart primary ext4 16MiB 100%

    # Create partitions
    {
        echo "t"
        echo "1"
        echo "C12A7328-F81F-11D2-BA4B-00A0C93EC93B"
        echo "w"
    } | fdisk "${disk}" &> /dev/null || true

    partprobe "${disk}"

    partition_char="$(if [[ ${disk: -1} == [0-9] ]]; then echo p; fi)"

    sleep 1

    wait_loopdev "${disk}${partition_char}1" 60 || {
        echo "Failure to create ${disk}${partition_char}1 in time"
        exit 1
    }

    sleep 1

    # Generate random uuid for bootfs
    root_uuid=$(uuidgen)

    # Create filesystems on partitions
    dd if=/dev/zero of="${disk}${partition_char}1" bs=1KB count=10 > /dev/null
    mkfs.ext4 -U "${root_uuid}" -L desktop-rootfs "${disk}${partition_char}1"

    # Mount partitions
    mkdir -p ${mount_point}/writable
    mount "${disk}${partition_char}1" ${mount_point}/writable


# Copy the rootfs to root partition
bsdtar -zxpf "${rootfs}" -C ${mount_point}/writable

# Create fstab entries
echo "# <file system>     <mount point>  <type>  <options>   <dump>  <fsck>" > ${mount_point}/writable/etc/fstab
echo "UUID=${root_uuid,,} /              ext4    defaults,noatime    0       1" >> ${mount_point}/writable/etc/fstab

# Write bootloader to disk image
if [ -f "./u-boot-rockchip.bin" ]; then
    dd if="./u-boot-rockchip.bin" of="${loop}" seek=1 bs=32k conv=fsync
else
	echo "./u-boot-rockchip.bin not found"
	exit 1
fi

mountpoint="${mount_point}/writable"

# u-boot para
fdt_name="rockchip/$2.dtb"
dtbs_install_path="/boot/dtbs/"
echo U_BOOT_FDT='"'"$fdt_name"'"' >> ${mount_point}/writable/etc/default/u-boot
echo U_BOOT_FDT_DIR='"'"$dtbs_install_path"'"' >> ${mount_point}/writable/etc/default/u-boot

kernel_version=$( ls ${mount_point}/writable/boot/vmlinuz* | sed 's/vmlinuz/ /' | awk '{ print $2 }' )

mount dev-live -t devtmpfs "$mountpoint/dev"
mount devpts-live -t devpts -o nodev,nosuid "$mountpoint/dev/pts"
mount proc-live -t proc "$mountpoint/proc"
mount sysfs-live -t sysfs "$mountpoint/sys"
mount securityfs -t securityfs "$mountpoint/sys/kernel/security"

# 【SDDM移行対応】lxdm から sddm に変更、不要なsudoを除去
chroot ${mount_point}/writable/ /bin/bash -c "
systemctl enable lightdm
systemctl enable firstboot-growroot.service
systemctl enable NetworkManager.service
systemctl enable systemd-timesyncd.service
"
# ====================================================================================

# User & Sudoers設定（タイポの修正とwheel自動有効化）
# Arch Linuxでは標準で /etc/sudoers の wheel グループコメントアウトを解除します
chroot ${mount_point}/writable/ /bin/bash -c "useradd -m -s /bin/bash setupadmin"
chroot ${mount_point}/writable/ /bin/bash -c "groupadd autologin"
chroot ${mount_point}/writable/ /bin/bash -c "usermod -aG wheel,users,video,autologin setupadmin"
sed -i 's/# %wheel ALL=(ALL:ALL) NOPASSWD: ALL/%wheel ALL=(ALL:ALL) NOPASSWD: ALL/' ${mount_point}/writable/etc/sudoers
sed -i 's/# %wheel ALL=(ALL:ALL) ALL/%wheel ALL=(ALL:ALL) ALL/' ${mount_point}/writable/etc/sudoers
echo 'setupadmin ALL=(ALL) NOPASSWD: ALL' >> ${mount_point}/writable/etc/sudoers.d/setupadmin

# setupadmin gui-wizard.sh 起動設定
mkdir -p ${mount_point}/writable/home/setupadmin/.config/labwc
echo '/usr/local/bin/gui-wizard.sh &' > ${mount_point}/writable/home/setupadmin/.config/labwc/autostart

tar zxf env.tar.gz -C ${mount_point}/writable/etc/skel/ 
echo "set mouse=" > ${mount_point}/writable/etc/skel/.vimrc
mkdir -p ${mount_point}/writable/etc/skel/.config/mpv
cp mpv.conf ${mount_point}/writable/etc/skel/.config/mpv/

# GitHubビルド用に mkinitcpio.conf を調整 (autodetectの削除、SATAモジュールの強制追加)
cp ${mount_point}/writable/etc/mkinitcpio.conf ${mount_point}/writable/etc/mkinitcpio.conf.org
sed -i 's/^MODULES=(.*/MODULES=(ahci sd_mod nvme mmc_block ext4)/' ${mount_point}/writable/etc/mkinitcpio.conf
sed -i 's/^HOOKS=(.*/HOOKS=(base systemd modconf kms keyboard sd-vconsole block filesystems fsck)/' ${mount_point}/writable/etc/mkinitcpio.conf

# その後、前述した通りchroot内で再ビルド
#chroot ${mount_point}/writable/ /bin/bash -c "mkinitcpio -P && /usr/local/bin/generate-extlinux.sh && sync"
chroot ${mount_point}/writable/ /bin/bash -c "mkinitcpio -P && sync"

# u-boot-update
chroot ${mount_point}/writable/ /usr/local/sbin/u-boot-update
sync --file-system
sync

umount "$mountpoint/sys/kernel/security"
umount "$mountpoint/sys"
umount "$mountpoint/proc"
umount "$mountpoint/dev/pts"
umount "$mountpoint/dev"
umount "$mountpoint"

# Umount partitions
trap '' EXIT

# Remove loop device
losetup -d "${loop}"

# Exit trap is no longer needed
#echo -e "\nCompressing $(basename "${img}.xz")\n"
#xz -v -9 -T0 "${img}"
#rm "${img}"
exit 0

