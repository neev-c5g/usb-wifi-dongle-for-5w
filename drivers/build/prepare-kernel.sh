#!/bin/bash
set -e
cd /w/linux-3.18.24; mkdir -p arch/arm/mach-tcc/include/mach
export ARCH=arm CROSS_COMPILE=/w/tc/bin/arm-eabi- 
cat > arch/arm/mach-tcc/Makefile </dev/null
printf 'zreladdr-y += 0x20008000\n' > arch/arm/mach-tcc/Makefile.boot
printf '#ifndef __MACH_IO_H\n#define __MACH_IO_H\n#define IO_SPACE_LIMIT 0xffffffff\n#define __io(a) __typesafe_io(a)\n#endif\n' > arch/arm/mach-tcc/include/mach/io.h
printf '#ifndef __MACH_IRQS_H\n#define __MACH_IRQS_H\n#define NR_IRQS 256\n#endif\n' > arch/arm/mach-tcc/include/mach/irqs.h
printf '#include <asm-generic/gpio.h>\n' > arch/arm/mach-tcc/include/mach/gpio.h
grep -q mach-tcc arch/arm/Makefile || sed -i 's/^machine-\$(CONFIG_ARCH_AT91).*/&\nmachine-$(CONFIG_ARCH_TCC) += tcc/' arch/arm/Makefile
# gcc 9 host: dtc yylloc
sed -i 's/^YYLTYPE yylloc;/extern YYLTYPE yylloc;/' scripts/dtc/dtc-lexer.lex.c_shipped scripts/dtc/dtc-lexer.l 2>/dev/null || true
cp /w/car.config .config
yes "" | make oldconfig >/w/old.log 2>&1 || true
diff <(grep -E '^CONFIG' /w/car.config | sort) <(grep -E '^CONFIG' .config | sort) > /w/cfg.diff || true
make -j8 modules_prepare > /w/prep.log 2>&1 || { tail -30 /w/prep.log; exit 1; }
echo prepared
# the car's own settings, exactly
perl -ne 'next unless /^CONFIG_(\w+)=(.*)$/; ($k,$v)=($1,$2); if($v eq "y"){print "#define CONFIG_$k 1\n"}elsif($v eq "m"){print "#define CONFIG_${k}_MODULE 1\n"}else{print "#define CONFIG_$k $v\n"}' /w/car.config > include/generated/autoconf.h
grep -E '^CONFIG' /w/car.config > include/config/auto.conf
cat include/config/kernel.release include/generated/utsrelease.h; touch Module.symvers
sed -i '/define CONFIG_WAKELOCK /d; s/CC_STACKPROTECTOR_STRONG/CC_STACKPROTECTOR_REGULAR/' include/generated/autoconf.h
sed -i 's/^CONFIG_CC_STACKPROTECTOR_STRONG=y/CONFIG_CC_STACKPROTECTOR_REGULAR=y/' include/config/auto.conf
