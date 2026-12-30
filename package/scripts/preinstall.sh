#!/system/bin/sh
# Runs before anything is copied. The driver is one kernel module: it goes with the kernel and the chip,
# not with the firmware's name. (insmod itself checks the rest, and a boot that ended inside insmod
# skips the driver the next time: svc/dongle.sh.)
R=${NGCORE_TEST_ROOT:-}
refuse() { echo "$1"; exit 1; }
read -r k 2>/dev/null < "$R/proc/sys/kernel/osrelease" || k=$(uname -r)
[ "$k" = 3.18.24-tcc ] || refuse "이 차의 커널($k)에 맞는 동글 드라이버가 없어 설치하지 않았습니다"
p=$(getprop ro.board.platform)
case "$p" in
  tcc803x*) ;;
  *) refuse "이 헤드유닛의 칩($p)에 맞는 동글 드라이버가 없어 설치하지 않았습니다" ;;
esac
exit 0
