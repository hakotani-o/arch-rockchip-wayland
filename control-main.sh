#!/bin/bash

start_time=`date`

	./base_u-boot.sh orangepi-5-rk3588s_defconfig
	./base_kernel.sh
	./base_rootfs.sh
	sudo ./disk_image.sh orangepi-5 rk3588s-orangepi-5
	./base_u-boot.sh orangepi-5-plus-rk3588_defconfig
	sudo ./disk_image.sh orangepi-5-plus rk3588-orangepi-5-plus

echo "$start_time"
date
