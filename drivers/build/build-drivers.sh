#!/bin/bash
F="-DCONFIG_LITTLE_ENDIAN -DCONFIG_IOCTL_CFG80211 -DRTW_USE_CFG80211_STA_EVENT"
C="ARCH=arm CROSS_COMPILE=/w/tc/bin/arm-eabi- KVER=3.18.24-tcc KSRC=/w/linux-3.18.24 CONFIG_PLATFORM_I386_PC=n"
(cd /w/src/rtl88x2bu* && make -j8 $C "USER_ccflags-y=$F" modules)
(cd /w/src/8812au* && make -j8 $C CONFIG_RTW_DEBUG=n CONFIG_PROC_DEBUG=y "USER_ccflags-y=$F" modules)
(cd /w/src/rtl8851bu* && make -j8 $C CONFIG_CONCURRENT_MODE=n _PLATFORM_FILES=platform/platform_ops.o "USER_EXTRA_CFLAGS=$F -DCONFIG_RADIO_WORK" modules)
mkdir -p /w/out; cp /w/src/*/*.ko /w/out/; for k in /w/out/*.ko; do /w/tc/bin/arm-eabi-strip -g $k; done
