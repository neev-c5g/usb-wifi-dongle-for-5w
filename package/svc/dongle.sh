#!/system/bin/sh
# USB Wi-Fi dongle driver for the wireless projection package (Gen5W tcc803x, Korea 260902).
#
# This service only puts the dongle in place of the head unit's own Wi-Fi: it loads the
# dongle's module (88x2bu, 8812au or 8851bu .ko) with the interface name wlan0, and keeps the projection AP on it: by default it runs hostapd and
# dnsmasq itself ("AP 직접 띄우기", direct_tick); with that setting off, the stock way (ap_tick).
#
# Steps, from boot (NEMESIS svcmgr, mode=restart):
#   1. AOA guard: the stock USB host service opens every new USB device's usbfs node and sends an
#      Android Accessory request; a Realtek dongle stops answering after that. Empty folders in the
#      free /dev/bus/usb/<bus>/<n> slots of the dongle's bus keep ueventd from making the dongle's
#      node (kernel drivers don't use usbfs). Other devices that land on a blocked slot get their
#      node back (folder removed, uevent "add").
#   2. Wait for Android (sys.boot_completed) and for the stock Wi-Fi to be quiet.
#   3. insmod <module>.ko ifname=wlan0, only when no wlan0 exists and our module isn't loaded.
#      A marker with the boot id is written first: a boot that ended inside insmod skips the next one.
#   4. Keep: re-arm the guard, log wlan0 / wlan.driver.status / AP changes.
#
# 0.1.8: a round (3 s) starts almost no processes. ps is read every 15 s, the car's power, gear and doors with
# one process a round, the AOA guard runs when the bus changed and once a minute.
#
# Toolbox + mksh only (no printf, sed, awk, tail, head, cut, tr, wc, sort, find, busybox).
export PATH=/sbin:/vendor/bin:/system/sbin:/system/bin:/system/xbin
ID=blackr.wifi.dongle
APP=${APP:-/data/nemesis/apps/$ID}
ST=${ST:-/data/local/tmp/$ID}
DRVD=${DRVD:-$APP/drv}
MODS="88x2bu 8812au 8851bu"
MOD=88x2bu   # the one for the dongle that is in, or the one that is loaded (pick)
IFN=wlan0
USB_SYS=${USB_SYS:-/sys/bus/usb/devices}
USBFS=${USBFS:-/dev/bus/usb}
NET=${NET:-/sys/class/net}
PROC=${PROC:-/proc}
GUARDF=${GUARDF:-/dev/.$ID.aoa}
BUSK=${BUSK:-/dev/.$ID.bus}   # $ST/bus over an update: preun.sh puts it here (this boot only)
# USB IDs in the modules (modinfo alias lines), vendor:product
IDS_88x2bu=" 0846:9055 0b05:1841 0b05:184c 0bda:b812 0bda:b82c 13b1:0043 13b1:0045 2001:331c 2001:331e 2001:331f 20f4:808a 2357:0115 2357:012d 2357:012e 2357:0138 7392:b822 7392:c822 "
IDS_8812au=" 0409:0408 0411:025d 04bb:0952 050d:1106 050d:1109 0586:3426 0789:016e 07b8:8812 0846:9051 0b05:17d2 0bda:8812 0bda:881a 0bda:881b 0bda:881c 0df6:0074 0e66:0022 1058:0632 13b1:003f 148f:9097 1740:0100 2001:330e 2001:3313 2001:3315 2001:3316 2019:ab30 20f4:805b 2357:0101 2357:0103 2357:010d 2357:010e 2357:010f 2357:0122 2604:0012 7392:a822 "
IDS_8851bu=" 0bda:b831 0bda:b851 3625:010b 7392:e611 "
CDID=0bda:1a2b   # a Realtek dongle that shows its driver disc first (cd_out)
umask 077

up() { _up=; { read _up _upx < $PROC/uptime; } 2>/dev/null; _up=${_up%%.*}; case "$_up" in ''|*[!0-9]*) _up=0 ;; esac; }
log() { up; echo "[${_up}s] $*"; }
rd() { _r=; { read -r _r < "$1"; } 2>/dev/null; }
bid() { rd $PROC/sys/kernel/random/boot_id; BID=${_r:-none}; }
n3() { case ${#1} in 1) echo 00$1 ;; 2) echo 0$1 ;; *) echo $1 ;; esac; }
N3=; v3() { case ${#1} in 1) N3=00$1 ;; 2) N3=0$1 ;; *) N3=$1 ;; esac; }
SYSMOD=${SYSMOD:-/sys/module}
has_mod() { [ -e $SYSMOD/$1/initstate ]; }   # only loadable modules have this file, so a built-in one does not count
# DMODN: the module for a dongle's ID; 1 when none has it
mod_of() {
  DMODN=
  case "$IDS_88x2bu" in *" $1 "*) DMODN=88x2bu; return 0 ;; esac
  case "$IDS_8812au" in *" $1 "*) DMODN=8812au; return 0 ;; esac
  case "$IDS_8851bu" in *" $1 "*) DMODN=8851bu; return 0 ;; esac
  return 1
}
is_id() { [ "$1" = $CDID ] || mod_of "$1"; }   # for the AOA guard: ours, as a disc too
pick() { MOD=$1; DRV=$DRVD/$1.ko; RFI=$PROC/net/rtl$1/$IFN/rf_info; }
loaded_mod() { for _m in $MODS; do has_mod $_m && { pick $_m; return 0; }; done; return 1; }

# DEV (sysfs dir), DID (vid:pid), DBUS, DNUM of the first supported dongle; 1 when none
find_dongle() {
  DEV=; DID=; DBUS=; DNUM=; DNEED=
  for _d in $USB_SYS/*; do
    case "${_d##*/}" in usb*|*:*) continue ;; esac
    rd $_d/idVendor; _v=$_r; rd $_d/idProduct; _p=$_r
    mod_of "$_v:$_p" || continue
    rd $_d/busnum; _b=$_r; rd $_d/devnum; _n=$_r
    case "$_b$_n" in ''|*[!0-9]*) continue ;; esac
    DEV=$_d; DID=$_v:$_p; DBUS=$_b; DNUM=$_n; DNEED=$DMODN
    return 0
  done
  return 1
}

# A dongle that shows its driver disc: the disc is ejected and it comes back as Wi-Fi. Once for each time it is
# plugged in, five times a boot at most; only a CD drive (SCSI type 5) of that very USB device.
SG=${SG:-/sys/class/scsi_generic}; CDOUT=${CDOUT:-$APP/bin/cdout}; CDN=0; CDLAST=
cd_out() {
  [ $CDN -lt 5 ] && [ -x $CDOUT ] || return 0
  for _s in $SG/sg*; do
    rd $_s/device/type; [ "$_r" = 5 ] || continue
    _q=$(cd -P $_s/device 2>/dev/null && pwd -P)
    while [ -n "$_q" ] && [ ! -f "$_q/idVendor" ]; do _q=${_q%/*}; done
    [ -n "$_q" ] || continue
    rd $_q/idVendor; _v=$_r; rd $_q/idProduct; [ "$_v:$_r" = $CDID ] || continue
    rd $_q/devnum; [ "$_r" != "$CDLAST" ] || continue
    CDLAST=$_r; CDN=$((CDN + 1)); rd $_s/dev
    log "dongle $CDID shows its driver disc (${_s##*/}): ejected -> $($CDOUT ${_r%%:*} ${_r##*:} 2>&1)"
    return 0
  done
}

# the bus's host controller path contains tcc-ehci: the modem's, never blocked
bus_modem() {
  _hp=$(cd -P "$USB_SYS/usb$1" 2>/dev/null && pwd -P)
  case "$_hp" in *tcc-ehci*) return 0 ;; esac
  return 1
}

# guard bus: the dongle's, else the one recorded on an earlier boot (same controller path), else (0.1.11: nothing
# plugged in yet after a first install) the outer port's: its controller is ehci-mux on this head unit
guard_bus() {
  GBUS=
  if [ -n "$DBUS" ]; then
    GBUS=$DBUS
    _hp=$(cd -P "$USB_SYS/usb$DBUS" 2>/dev/null && pwd -P)
    if [ -n "$_hp" ] && [ "$_hp" != "$BUSW" ]; then echo "$DBUS $_hp" > $ST/bus 2>/dev/null; BUSW=$_hp; fi
  elif [ -f $ST/bus ]; then
    _rb=; _rp=; read _rb _rp < $ST/bus 2>/dev/null
    _hp=$(cd -P "$USB_SYS/usb$_rb" 2>/dev/null && pwd -P)
    [ -n "$_rp" ] && [ "$_hp" = "$_rp" ] && GBUS=$_rb
  fi
  [ -n "$GBUS" ] || for _d in $USB_SYS/usb*; do
    case "$(cd -P "$_d" 2>/dev/null && pwd -P)" in */ehci-mux*) GBUS=${_d##*/usb}; break ;; esac
  done
  case "$GBUS" in ''|*[!0-9]*) GBUS=; return 1 ;; esac
  [ "$GBUS" -ge 1 ] && [ "$GBUS" -le 127 ] || { GBUS=; return 1; }
  bus_modem $GBUS && { GBUS=; return 1; }
  return 0
}

# devnums on the guard bus of devices that aren't supported dongles (wired phone, hub, card reader):
# their slots are never blocked
taken() {
  TAKEN=" "
  for _d in $USB_SYS/*; do
    case "${_d##*/}" in usb*|*:*) continue ;; esac
    rd $_d/busnum; [ "$_r" = "$GBUS" ] || continue
    rd $_d/idVendor; _v=$_r; rd $_d/idProduct; _p=$_r
    is_id "$_v:$_p" && continue
    rd $_d/devnum; case "$_r" in ''|*[!0-9]*) ;; *) TAKEN="$TAKEN$_r " ;; esac
  done
}

# empty folders in the free slots 002..127 of the guard bus; recorded in $GUARDF (tmpfs, this boot)
guard_arm() {
  GMADE=0
  taken
  v3 $GBUS; _gp=$USBFS/$N3
  [ -d $_gp ] && [ ! -L $_gp ] || return 0
  _g1=; [ -f $GUARDF ] && read _g1 < $GUARDF 2>/dev/null
  [ "$_g1" = "$BID" ] || { echo "$BID" > $GUARDF 2>/dev/null || return 0; }
  _i=2
  while [ $_i -le 127 ]; do
    v3 $_i; _s=$_gp/$N3
    if [ ! -e $_s ] && [ ! -L $_s ] && case "$TAKEN" in *" $_i "*) false ;; *) true ;; esac; then
      mkdir $_s 2>/dev/null && { echo "$_s" >> $GUARDF; GMADE=$((GMADE + 1)); }
    fi
    _i=$((_i + 1))
  done
  return 0
}

# the dongle's node made before the guard: replaced by an empty folder
guard_swap() {
  [ -n "$DBUS" ] && [ "$DBUS" = "$GBUS" ] || return 0
  _s=$USBFS/$(n3 $DBUS)/$(n3 $DNUM)
  [ -d $_s ] && return 0
  if [ -e $_s ] && [ ! -L $_s ] && rm -f $_s 2>/dev/null && mkdir $_s 2>/dev/null; then
    echo "$_s" >> $GUARDF
    log "AOA guard: the dongle's node existed before the guard ($_s): replaced by an empty folder (the stock AOA request may already have reached it: unplug and replug the dongle if wlan0 doesn't come up)"
  fi
}

# a device on the guard bus that isn't a supported dongle or a hub, sitting on one of our folders:
# folder removed, uevent add (so a wired phone works)
guard_others() {
  [ -n "$GBUS" ] && [ -f $GUARDF ] || return 0
  for _d in $USB_SYS/*; do
    case "${_d##*/}" in usb*|*:*) continue ;; esac
    rd $_d/busnum; [ "$_r" = "$GBUS" ] || continue
    rd $_d/idVendor; _v=$_r; rd $_d/idProduct; _p=$_r
    is_id "$_v:$_p" && continue
    rd $_d/devnum; _n=$_r
    case "$_n" in ''|*[!0-9]*) continue ;; esac
    _s=$USBFS/$(n3 $GBUS)/$(n3 $_n)
    [ -d $_s ] && [ ! -L $_s ] || continue
    grep -q "^$_s\$" $GUARDF 2>/dev/null || continue
    rmdir $_s 2>/dev/null && echo add > $_d/uevent 2>/dev/null && log "AOA guard: gave $_v:$_p its node back ($_s)"
  done
}

USIG=; GHOT=0; GAT=0; BUSW=
guard() {
  [ -f $ST/noguard ] && return 0
  _sig=; for _d in $USB_SYS/*; do case "${_d##*/}" in *:*) continue ;; esac; rd $_d/devnum; _sig="$_sig ${_d##*/}=$_r"; done
  up
  if [ "$_sig" != "$USIG" ]; then USIG=$_sig; GHOT=4; fi
  if [ $GHOT -gt 0 ]; then GHOT=$((GHOT - 1)); elif [ $_up -lt $GAT ]; then return 0; fi
  GAT=$((_up + 60))
  find_dongle
  guard_bus || return 0
  guard_arm
  [ $GMADE -gt 0 ] && log "AOA guard: bus $(n3 $GBUS), $GMADE free slots blocked"
  guard_swap
  guard_others
}

# stock Wi-Fi busy: its hostapd or wpa_supplicant running
# (a dead hostapd left as a zombie, state Z, doesn't count: on this car the stock one dies at boot,
# with no Wi-Fi chip, and stays a zombie)
PSOUT=; PSAT=0; NL='
'
psnow() { up; PSOUT=$(ps 2>/dev/null); PSAT=$((_up + ${PS_GAP:-15})); }
psdue() { up; [ $_up -lt $PSAT ] && [ -n "$PSOUT" ] || psnow; }
nlive() {   # NLIVE: processes named like $1 in PSOUT that aren't zombies; no fork
  NLIVE=0; case "$PSOUT" in *$1*) ;; *) return 0 ;; esac
  _ifs=$IFS; IFS=$NL
  for _l in $PSOUT; do case "$_l" in *" Z "*) ;; *$1*) NLIVE=$((NLIVE + 1)) ;; esac; done
  IFS=$_ifs
}
live() { psdue; nlive "$1"; [ $NLIVE -gt 0 ]; }
stock_busy() { psnow; nlive hostapd; [ $NLIVE -gt 0 ] && return 0; nlive wpa_supplicant; [ $NLIVE -gt 0 ]; }   # before insmod: always asked fresh

# The projection AP on the dongle's wlan0, through the core's own tool (WifiAp: the stock
# setWifiApEnabledForConnectivity). The stock system brings it
# up once each boot, from about 15 s, before the dongle's driver is in: the stock hostapd then dies
# on a wlan0 that isn't there, and nothing starts it again. So once wlan0 is ours and no hostapd is
# alive: stop (clears a stale "on") and start mode 2. The AP stays on whether a phone is connected
# or not: whenever it is gone (stock turned it off, hostapd died) it is started again, for as long
# as the dongle's wlan0 is there. AP_GAP s between tries for the first AP_FAST tries, then AP_SLOW s.
WIFIAP_JAR=${WIFIAP_JAR:-/data/ngcore/lib/ngcore.jar}
AP_FAST=${AP_FAST:-6}
AP_GAP=${AP_GAP:-20}
AP_SLOW=${AP_SLOW:-60}
APN=0; APAT=0; APPK=0; SIFX=; SNEW=0
# Parked (0.1.6, the owner's rule): the AP goes off only when, in this boot, the car's power has
# switched from on to off (the moment the stock goodbye animation plays) and after that, still in P,
# a door is opened. It comes back as soon as the power reads on again.
#   - A boot that starts with the car off (getting in, the door opened and closed before the car is on)
#     never counts: the AP stays on whether a phone is connected or not.
# Readings come from the 5W core's vehicle service (0.1.7). An empty or unknown ("-") reading changes
# nothing.
# 0.1.11: power, gear and doors come with one call every round (getting out within 9 s of the switch-off was
# missed), and the rule's state outlives a restart of this service (PARKF, this boot only).
# What must never switch the AP off while the car is used:
#   - "system_ready" is what the stock power service says after its own start (Android restarted with the car on),
#     until the car tells it more: it counts as unknown, not as switched off.
#   - one look that isn't "on" is not enough: the car is off on the next look too (3 s), the door may be seen on either.
#   - parked and then no answer about the power for 20 rounds (about a minute): nobody would see the car go on again,
#     so the AP comes back.
PARKF=${PARKF:-/dev/.$ID.park}
SEENON=0; OFFSEEN=0; PARKED=0; PWLAST=; PKN=0; PSAVED=; DOORSEEN=0; PWNO=0
CARTOOL=${CARTOOL:-/data/ngcore/bin/car}
car_now() {   # _pw, _gp, _dc: empty when unknown
  _pw=; _gp=; _dc=; set -- $($CARTOOL power gear.park doors.closed 2>/dev/null)
  while [ $# -ge 2 ]; do
    case "$1 $2" in *" -"|"power system_ready") ;; "power "*) _pw=$2 ;; "gear.park "*) _gp=$2 ;; "doors.closed "*) _dc=$2 ;; esac
    shift 2
  done
}
park_tick() {
  car_now
  if [ -z "$_pw" ]; then
    [ $PARKED = 1 ] && [ $((PWNO = PWNO + 1)) -ge 20 ] || return 0
    PARKED=0; OFFSEEN=0; DOORSEEN=0; PWNO=0; log "park: the car's power can't be read any more: AP back"; return 0
  fi
  PWNO=0
  [ "$_pw" = "$PWLAST" ] || { log "car power: ${PWLAST:-?} -> $_pw"; PWLAST=$_pw; }
  if [ "$_pw" = on ]; then
    SEENON=1; OFFSEEN=0; DOORSEEN=0
    [ $PARKED = 0 ] || { PARKED=0; log "park: the car is on again: AP back"; }
    return 0
  fi
  [ $PARKED = 0 ] || return 0
  [ $SEENON = 1 ] || return 0
  [ "$_dc" = 0 ] && [ "$_gp" = 1 ] && DOORSEEN=1
  if [ $OFFSEEN = 0 ]; then
    OFFSEEN=1; log "park: switched off (on -> $_pw): the AP stays on until a door is opened in P"; return 0
  fi
  [ $DOORSEEN = 1 ] || return 0
  PARKED=1; log "park: a door opened in P after the switch-off: AP off until the car is on"
}
parked() { [ $PARKED = 1 ]; }
park_save() { _pv="$BID $SEENON $OFFSEEN $PARKED"; [ "$_pv" = "$PSAVED" ] || { echo "$_pv" > $PARKF; PSAVED=$_pv; } 2>/dev/null; }
park_load() {
  _pb=; _p1=; _p2=; _p3=; { read -r _pb _p1 _p2 _p3 < $PARKF; } 2>/dev/null
  [ "$_pb" = "$BID" ] || return 0
  case "$_p1$_p2$_p3" in [01][01][01]) SEENON=$_p1; OFFSEEN=$_p2; PARKED=$_p3 ;; esac
}
wifiap() { CLASSPATH=$WIFIAP_JAR app_process /system/bin hmgapi.engine.WifiAp "$@" 2>&1; }
ap_tick() {
  # our module holds wlan0 (whatever load() concluded: a slow insmod can still end well)
  has_mod $MOD && [ -e $NET/$IFN ] || return 0
  if parked; then
    if [ $APPK = 0 ]; then
      APPK=1; _r1=$(wifiap stop); PSAT=0
      log "AP: car parked (switched off, door opened): AP off until the car is on (stop -> $_r1)"
    elif live hostapd; then
      _r0=$(ndc softap stopap 2>&1); PSAT=0; log "AP: hostapd alive while parked: ndc stopap -> $_r0"
    fi
    return 0
  fi
  [ $APPK = 0 ] || { log "AP: car on again: AP back"; APPK=0; APN=0; APAT=0; }
  # hostapd outlives its wlan0: after a dongle that dropped and came back it runs, on nothing (0.1.11)
  rd $NET/$IFN/ifindex
  if [ -n "$_r" ] && [ "$_r" != "$SIFX" ]; then
    [ -z "$SIFX" ] || { log "AP: $IFN was made anew ($SIFX -> $_r): AP started again on it"; SNEW=1; APN=0; APAT=0; }
    SIFX=$_r
  fi
  if [ $SNEW = 0 ] && live hostapd; then [ $APN = 0 ] || { log "AP: up (hostapd alive)"; APN=0; APAT=0; }; return 0; fi
  up; [ $_up -ge $APAT ] || return 0
  [ -f $WIFIAP_JAR ] || { [ $APAT = 0 ] && log "AP: $WIFIAP_JAR not there (5W core not installed?)"; up; APAT=$((_up + 600)); return 0; }
  APN=$((APN + 1)); SNEW=0
  # netd keeps the dead boot hostapd as its running SoftAP (a zombie it never reaped) and then refuses
  # a new start ("already running"): stopap reaps it. Then the stock stop/start through Android.
  _r0=$(ndc softap stopap 2>&1); _r1=$(wifiap stop); _r2=$(wifiap start 2); PSAT=0
  log "AP: try $APN: ndc stopap -> $_r0; stop -> $_r1; start 2 -> $_r2"
  up; if [ $APN -lt $AP_FAST ]; then APAT=$((_up + AP_GAP)); else APAT=$((_up + AP_SLOW)); fi
}

# "AP 직접 띄우기" (the wireless mod's setting direct_ap, on unless the owner turned it off): this
# service runs the AP itself on the dongle's wlan0, without Android's Wi-Fi service:
#   - the network is the stock CarPlay one, as the Wi-Fi service gives it to the stock apps
#     (bin/apcred.jar: getWifiApConfiguration ConnectivitySSID / ConnectivityPSK), so what the iPhone
#     and the Android phone are told over Bluetooth is this AP's; read again when a stock Wi-Fi
#     settings file changed and every CRED_GAP s, and
#     hostapd is restarted when it changed (the stock "new key");
#   - wlan0 gets the stock AP's address (192.168.0.1/24: the phones expect that
#     subnet), then the stock /system/bin/hostapd (nl80211) and the stock /system/bin/dnsmasq
#     (DHCP .10-.50) as children of this service;
#   - 5 GHz channel 149 (40 MHz) first; when hostapd ends within HFAST_S s twice, the next of
#     CHANS (non-DFS 5 GHz, then 2.4 GHz 6);
#   - a stock hostapd on wlan0 (a stock app) is stopped (ndc softap stopap);
#   - DPROP=1 while hostapd and dnsmasq both run: the mod then answers "AP on, mode 2" to the
#     Android Auto apps and skips its stock AP call (the mod's DirectAp);
#   - parked (switched off in this boot, then a door opened in P), the setting turned off, wlan0 gone: both stop, DPROP=0.
# The SSID and password are never logged.
DSET=${DSET:-/data/ngcore/settings/wireless-carplay-aa.json}
DMOD=${DMOD:-/data/ngcore/mods/wireless-carplay-aa}
DPROP=sys.wifidongle.ap
AP_IP=192.168.0.1
DW=${DW:-$ST/ap}
HCONF=${HCONF:-/data/misc/wifi/hostapd-dongle.conf}
APCRED=${APCRED:-$APP/bin/apcred.jar}
DANPUNG=${DANPUNG:-/data/nemesis/apps/danpung}
REPLY=${REPLY:-$APP/bin/reply.so}
CHANS=${CHANS:-149 157 36 44 6}
CRED_GAP=${CRED_GAP:-600}
WIFID=${WIFID:-/data/misc/wifi}
HFAST_S=${HFAST_S:-10}
# The AP's name: this head unit's own, "Hyundai_" and 6 letters/digits made from its serial number
# (bin/apcred.jar ApName), the same every boot and different from other cars. Published in NPROP: the
# wireless mod gives this name, with the stock CarPlay password, to the iPhone (iAP2) and the Android
# Auto apps while the direct AP runs. The stock CarPlay Wi-Fi settings themselves stay as they are.
# 0.1.11: published by hstart, so it is always the name on the air; a name that is read late counts from the next
# start of the AP on. Five tries, 5 / 20 / 45 / 80 s apart.
NPROP=sys.wifidongle.ssid
APNAME=; NPUB=-; NAMEN=0; NAMEAT=0
apname() {
  [ -z "$APNAME" ] && [ $NAMEN -lt 5 ] && [ $_up -ge $NAMEAT ] || return 0
  NAMEN=$((NAMEN + 1)); NAMEAT=$((_up + NAMEN * NAMEN * 5))
  _an=$(CLASSPATH=$APCRED app_process /system/bin ApName 2>&1)
  case "$_an" in Hyundai_[0-9A-Z][0-9A-Z][0-9A-Z][0-9A-Z][0-9A-Z][0-9A-Z]) APNAME=$_an; log "AP direct: AP name $APNAME (from the head unit's serial number)" ;;
    *) dlog "AP name not made (${_an:-no answer}): the stock CarPlay name is used" ;; esac
}
DHCPBY=; HPID=; HCH=; DPID=; HIFX=; CHI=1; HSTART=0; HFAILS=0; HAT=0; CREDAT=0; CREDMIN=0; SSID=; PSK=; DLAST=; DMODE=
# 0.1.12: the switch is our projection's. A file it left behind is no longer anybody's choice: nobody could change it.
direct_on() { [ -f $DSET ] && [ -d $DMOD ] || return 0; ! grep -q '"direct_ap" *: *false' $DSET 2>/dev/null; }
# a child of ours, by pid, still running as $2 (not a zombie)
alive() { [ -n "$1" ] || return 1; _sn=; _ss=; { read _sp _sn _ss _sr < $PROC/$1/stat; } 2>/dev/null; [ "$_sn" = "($2)" ] && [ -n "$_ss" ] && [ "$_ss" != Z ]; }
dlog() { [ "$DLAST" = "$1" ] && return 0; DLAST=$1; log "AP direct: $1"; }
# a stock Wi-Fi settings file written since the last look (ours doesn't count); no fork
cred_new() {
  [ -f $DW/credat ] || return 1
  for _c in $WIFID/*.conf; do case "$_c" in "$HCONF"|*supplicant*) continue ;; esac; [ "$_c" -nt $DW/credat ] && return 0; done
  return 1
}
cred() {
  mkdir -p $DW; rm -f $DW/cred; : > $DW/credat
  _co=$(CLASSPATH=$APCRED app_process /system/bin ApCred $DW/cred 2>&1)
  _s=; _p=; { read -r _s; read -r _p; } < $DW/cred 2>/dev/null
  rm -f $DW/cred
  case "$_co" in OK*) ;; *) _s= ;; esac
  [ -n "$_s" ] && [ ${#_p} -ge 8 ] || { dlog "can't read the CarPlay Wi-Fi network: ${_co:-no answer}"; return 1; }
  if [ "$_s" != "$SSID" ] || [ "$_p" != "$PSK" ]; then
    [ -n "$SSID" ] && log "AP direct: the CarPlay network changed (${_co#OK }): AP restarted with it"
    [ -z "$SSID" ] && log "AP direct: CarPlay network read (${_co#OK })"
    SSID=$_s; PSK=$_p; CHANGED=1
  fi
  return 0
}
# hostapd reads its file as the wifi user (group 1010); only this service, as root, writes it. Before it gets its name.
# Danpung takes a file of root or wifi that nobody else may write (0.1.10 had 1000:1010 660). The wireless ADB app takes
# one of root or system only, or it never listens (0.1.12 had 1010:1010 600). 0:1010 640 suits both.
own() { chown 0:1010 $1 2>/dev/null; chmod 640 $1; }
# $1: the channel. The upper half of a 40 MHz pair has its partner below it
hconf() {
  case $1 in 40|48|153|161) _ht='[HT40-]' ;; *) _ht='[HT40+]' ;; esac
  if [ $1 -le 14 ]; then _hm=g; _ht='[SHORT-GI-20]'; else _hm=a; _ht="$_ht[SHORT-GI-20][SHORT-GI-40]"; fi
  rm -f $HCONF.tmp   # one that is there would keep its old rights
  { print -r -- "interface=$IFN"; print -r -- "driver=nl80211"; print -r -- "ctrl_interface=/data/misc/wifi/hostapd"
    print -r -- "ssid=${APNAME:-$SSID}"; print -r -- "channel=$1"; print -r -- "hw_mode=$_hm"; print -r -- "ieee80211n=1"
    print -r -- "ht_capab=$_ht"; print -r -- "max_num_sta=5"; print -r -- "ignore_broadcast_ssid=0"; print -r -- "wpa=2"
    print -r -- "wpa_key_mgmt=WPA-PSK"; print -r -- "rsn_pairwise=CCMP"; print -r -- "wpa_passphrase=$PSK"; } > $HCONF.tmp 2>/dev/null || return 1
  own $HCONF.tmp && mv $HCONF.tmp $HCONF && HCH=$1
}
chan() { set -- $CHANS; [ $CHI -le $# ] || CHI=1; eval "CH=\${$CHI}"; }
ip_on() {   # 192.168.0.0/24 is on wlan0 (route table, no fork); the address itself once a minute
  _ro=1; { while read -r _ri _rd _rx; do [ "$_ri $_rd" = "$IFN 0000A8C0" ] && _ro=0; done; } < $PROC/net/route 2>/dev/null
  [ $_ro = 0 ] || return 1
  up; [ $_up -ge ${IPAT:-0} ] || return 0
  IPAT=$((_up + 60)); ifconfig $IFN 2>/dev/null | grep -q "ip $AP_IP "
}
ip_set() {
  ip_on && return 0
  ifconfig $IFN $AP_IP netmask 255.255.255.0 up 2>/dev/null
  ip_on || ndc interface setcfg $IFN $AP_IP 24 up >/dev/null 2>&1
  ip_on
}
DP=; setp() { [ "$DP" = "$1" ] || { setprop $DPROP $1 2>/dev/null; DP=$1; }; }   # nobody else writes it
dstop() {
  HAT=0; [ -n "$HPID$DPID" ] || { setp 0; return 0; }
  [ -n "$HPID" ] && kill $HPID 2>/dev/null
  [ -n "$DPID" ] && kill $DPID 2>/dev/null
  rd $DW/dnsin; [ -n "$_r" ] && kill $_r 2>/dev/null
  setp 0
  rm -f $DW/hostapd.pid $DW/dnsmasq.pid $DW/dnsin
  HPID=; DPID=; log "AP direct: stopped ($1)"
}
# stopped and gone: a hostapd that is still ending takes wlan0 down when it goes, and looks like a stock one
dhalt() {
  _oh=$HPID; _od=$DPID; dstop "$1"; _w=0
  while [ $_w -lt 4 ] && { alive "$_oh" hostapd || alive "$_od" dnsmasq; }; do sleep 1; _w=$((_w + 1)); done
  alive "$_oh" hostapd && kill -9 $_oh 2>/dev/null
  alive "$_od" dnsmasq && kill -9 $_od 2>/dev/null
  IPAT=0; PSAT=0
}
hstart() {
  hconf $CH || { dlog "can't write $HCONF"; return 1; }
  [ "$NPUB" = "$APNAME" ] || { setprop $NPROP "$APNAME" 2>/dev/null; NPUB=$APNAME; }
  # bin/reply.so: Danpung gets its answers from this hostapd (dongle/reply.c)
  if [ -e $DANPUNG ] && [ -f $REPLY ]; then LD_PRELOAD=$REPLY hostapd -e /data/misc/wifi/entropy.bin $HCONF > /dev/null 2>&1 &
  else hostapd -e /data/misc/wifi/entropy.bin $HCONF > /dev/null 2>&1 & fi
  HPID=$!; echo $HPID > $DW/hostapd.pid; up; HSTART=$_up; PSAT=0; rd $NET/$IFN/ifindex; HIFX=$_r
  log "AP direct: hostapd started on $IFN, channel $CH (pid $HPID)"
}
dstart() {
  # Android's dnsmasq reads netd's commands from its stdin and ends at end of file: a pipe from a
  # long sleep keeps that open (the sleep's pid is kept to stop it with dnsmasq)
  # its pid: the one dnsmasq writes (--pid-file), not $! (a pipeline's)
  rm -f $DW/dnsmasq.run
  { sleep 2147483 & echo $! > $DW/dnsin; wait; } | dnsmasq --keep-in-foreground --no-resolv --no-poll --dhcp-authoritative \
    --pid-file=$DW/dnsmasq.run --interface=$IFN --bind-interfaces --dhcp-range=192.168.0.10,192.168.0.50,255.255.255.0,1h \
    --dhcp-option=3 --dhcp-option=6 > /dev/null 2>&1 &
  DPID=; _w=0
  while [ $_w -lt 5 ]; do rd $DW/dnsmasq.run; alive "$_r" dnsmasq && { DPID=$_r; break; }; sleep 1; _w=$((_w + 1)); done
  if [ -n "$DPID" ]; then echo $DPID > $DW/dnsmasq.pid; log "AP direct: dnsmasq started (pid $DPID)"; return 0; fi
  log "AP direct: dnsmasq didn't start (no pid after 5 s)"; rd $DW/dnsin; [ -n "$_r" ] && kill $_r 2>/dev/null; rm -f $DW/dnsin
  return 1
}
# other hostapd processes than ours: the stock one (netd)
stock_hostapd() {
  _o=0; alive "$HPID" hostapd && _o=1
  psdue; nlive hostapd; [ $NLIVE -gt $_o ] || return 1
  psnow; nlive hostapd; [ $NLIVE -gt $_o ]   # an old list may still name ours: asked again before anything is stopped
}
stock_off() {
  stock_hostapd || return 0
  _r0=$(ndc softap stopap 2>&1); log "AP direct: stock hostapd on $IFN stopped (ndc softap stopap -> $_r0)"; PSAT=0
}
# hostapd turns the two halves of our 40 MHz channel round when a neighbour is on the other one (149 -> 153). Danpung
# compares the file with what is on the air: the file follows, hostapd runs on (it reads it only at its start).
chan_real() {
  rd $RFI; _cr=${_r#cur_ch=}; _cr=${_cr%%,*}
  case "$HCH $_cr" in
    "149 153"|"153 149"|"157 161"|"161 157"|"36 40"|"40 36"|"44 48"|"48 44") ;;
    *) return 0 ;;   # the same, nothing to read, or a channel that isn't ours yet
  esac
  _co=$HCH; hconf $_cr && log "AP direct: hostapd sends on channel $_cr (asked for $_co): written in its file"
}
direct_tick() {
  [ -d $DW ] || mkdir -p $DW
  has_mod $MOD && [ -e $NET/$IFN ] || { dstop "no $IFN"; return 0; }
  if parked; then   # 0.1.11: a stock AP doesn't come on either
    if [ -n "$HPID$DPID" ]; then dhalt "car parked: off until the car is on"
    else   # at the pace of ps (15 s), also when that one can't be stopped
      setp 0; up; [ $_up -lt $PSAT ] || { stock_off; [ $PSAT != 0 ] || PSAT=$((_up + ${PS_GAP:-15})); }
    fi
    return 0
  fi
  # 0.1.10: hostapd stays alive when its wlan0 goes away. A dongle that dropped off the bus and came back
  # (seen in the car: the USB port's power was switched off for 50 ms) has a new wlan0 without an AP;
  # so has one that something else switched off (flags without UP). Then ours starts again on it, at once.
  if [ -n "$HPID" ]; then
    _why=; rd $NET/$IFN/ifindex; [ "$_r" = "$HIFX" ] || _why="$IFN was made anew (${HIFX:-?} -> ${_r:-?})"
    [ -n "$_why" ] || { rd $NET/$IFN/flags; case "$_r" in 0x*[02468aceACE]) up; [ $((_up - HSTART)) -lt $HFAST_S ] || _why="$IFN was switched off" ;; esac; }
    [ -z "$_why" ] || dhalt "$_why"
  fi
  up
  CHANGED=0
  apname
  if [ -z "$SSID" ] || [ $_up -ge $CREDAT ] || { [ $_up -ge $CREDMIN ] && cred_new; }; then CREDAT=$((_up + CRED_GAP)); CREDMIN=$((_up + 60)); cred || { CREDAT=$((_up + 15)); [ -n "$HPID" ] || return 0; }; fi
  [ $CHANGED = 1 ] && [ -n "$HPID" ] && dhalt "the CarPlay network changed"
  stock_off
  ip_set || dlog "can't set $AP_IP on $IFN"
  if ! alive "$HPID" hostapd; then
    if [ -n "$HPID" ]; then
      setp 0; up; _ran=$((_up - HSTART))
      if [ $_ran -lt $HFAST_S ]; then HFAILS=$((HFAILS + 1)); else HFAILS=0; fi
      log "AP direct: hostapd ended after ${_ran}s on channel $CH"
      HPID=; rm -f $DW/hostapd.pid
      if [ $HFAILS -ge 2 ]; then CHI=$((CHI + 1)); HFAILS=0; chan; log "AP direct: next channel $CH"; fi
      HAT=$((_up + 3))
    fi
    up; [ $_up -ge $HAT ] || return 0
    chan; hstart; return 0
  fi
  # DHCP: ours, or the stock one netd runs on wlan0 (started with the stock AP; it holds the DHCP port, so ours can't start next to it, and it serves the same subnet)
  # ours ended or not started yet: an old list may still name it
  alive "$DPID" dnsmasq || [ "$DHCPBY" = stock ] || PSAT=0
  if ! alive "$DPID" dnsmasq && live dnsmasq; then
    [ "$DHCPBY" = stock ] || { log "AP direct: the stock dnsmasq (netd) serves DHCP"; DHCPBY=stock; }
  elif ! alive "$DPID" dnsmasq; then
    DHCPBY=ours
    [ -n "$DPID" ] && log "AP direct: dnsmasq ended"
    rd $DW/dnsin; [ -n "$_r" ] && kill $_r 2>/dev/null
    dstart || return 0
  fi
  up; [ $((_up - HSTART)) -ge 30 ] && HFAILS=0
  if [ "$DP" != 1 ]; then
    [ $((_up - HSTART)) -ge 3 ] || return 0   # hostapd looks around before it sends (40 MHz): not said earlier than that
    log "AP direct: up (channel $CH, $AP_IP, DHCP)"
  fi
  chan_real
  setp 1
}
# a restarted service: the last instance's hostapd / dnsmasq (pid files, checked by name) go
dclean() {
  # $DW outlives a restart of the head unit, process numbers don't
  [ -d $DW ] || mkdir -p $DW
  rd $DW/boot; [ "$_r" = "$BID" ] || { rm -f $DW/hostapd.pid $DW/dnsmasq.pid $DW/dnsin; echo $BID > $DW/boot; }
  rd $DW/hostapd.pid; alive "$_r" hostapd && { kill $_r 2>/dev/null; log "AP direct: last run's hostapd stopped"; }
  rd $DW/dnsmasq.pid; alive "$_r" dnsmasq && { kill $_r 2>/dev/null; log "AP direct: last run's dnsmasq stopped"; }
  rd $DW/dnsin; { alive "$_r" sleep || alive "$_r" sh; } && kill $_r 2>/dev/null   # mksh's sleep is its own: the holder is a sh
  rm -f $DW/hostapd.pid $DW/dnsmasq.pid $DW/dnsin $HCONF.tmp
  [ ! -f $HCONF ] || own $HCONF   # one that 0.1.11 or older wrote
  setp 0
}
# the AP, as the owner set it: direct (this service) or the stock way (ap_tick)
ap_keep() {
  # without our driver there is no AP to switch off: the car is asked every third round only, to know the switch-off
  if has_mod $MOD || [ $((PKN = (PKN + 1) % 3)) = 1 ]; then park_tick; park_save; fi
  if direct_on; then
    [ "$DMODE" = direct ] || { log "AP: direct mode (setting direct_ap on)"; DMODE=direct; }
    direct_tick
  else
    [ "$DMODE" = stock ] || { log "AP: stock mode (setting direct_ap off)"; DMODE=stock; SIFX=; dstop "setting off"; }
    ap_tick
  fi
}

# on the car's screen, like the stock notices
say() { am broadcast -a com.hkmc.intent.action.TOAST -e com.hkmc.intent.extra.TOAST_MESSAGE "$1" --ez com.hkmc.intent.extra.TOAST_POPUPSHOWING true >/dev/null 2>&1; }
# the marker of a load that ended; to the disk at once, or a power cut brings it back
untry() { rm -f $ST/try; sync & }

load() {
  pick $DNEED
  if [ ! -s $DRV ]; then log "driver: $DRV missing"; return 1; fi
  if [ -e $NET/$IFN ]; then log "driver: $IFN already exists (another driver has it), dongle not loaded this boot"; return 1; fi
  echo "$BID" > $ST/try.tmp 2>/dev/null && mv $ST/try.tmp $ST/try 2>/dev/null
  _t=; [ -f $ST/try ] && read _t < $ST/try 2>/dev/null
  [ "$_t" = "$BID" ] || { log "driver: can't write $ST/try, not loading"; return 1; }
  rm -f $ST/rc
  sync   # the marker is for a kernel that dies in insmod: /data itself writes only every 5 s
  log "driver: insmod $MOD ifname=$IFN (dongle $DID, bus $DBUS)"
  ( insmod $DRV ifname=$IFN if2name=wlx%d > $ST/insmod.out 2>&1; echo $? > $ST/rc.tmp && mv $ST/rc.tmp $ST/rc ) &
  _w=0
  while [ ! -f $ST/rc ] && [ $_w -lt 15 ]; do sleep 1; _w=$((_w + 1)); done
  _rc=; [ -f $ST/rc ] && read _rc < $ST/rc 2>/dev/null
  _o=; [ -s $ST/insmod.out ] && read -r _o < $ST/insmod.out 2>/dev/null
  if [ -z "$_rc" ]; then log "driver: insmod still running after 15 s"; return 1; fi
  if [ "$_rc" != 0 ] || ! has_mod $MOD; then log "driver: insmod failed (rc=$_rc ${_o})"; untry; return 1; fi
  untry; _w=0   # insmod came back: whatever wlan0 does now is no hang
  while [ ! -e $NET/$IFN ] && [ $_w -lt 10 ]; do sleep 1; _w=$((_w + 1)); done
  DSN=0
  if [ -e $NET/$IFN ]; then
    _dl=$(cd -P $NET/$IFN/device/driver 2>/dev/null && pwd -P)
    log "driver: loaded, $IFN is up as ${_dl##*/}"
    return 0
  fi
  log "driver: module loaded but no $IFN yet (is the dongle plugged in?)"
  find_dongle && say "USB Wi-Fi 동글이 응답하지 않습니다. 동글을 뺐다가 다시 꽂아 주세요" &
  return 0
}

# HAL view of the driver; set to ok while our module holds wlan0 (not verified on this car: logged)
DSN=0; _ds=
drvstat() {
  DSN=$((DSN - 1)); [ $DSN -lt 0 ] || return 0
  DSN=9; _ds=$(getprop wlan.driver.status 2>/dev/null)
  if has_mod $MOD && [ -e $NET/$IFN ] && [ "$_ds" != ok ] && [ ! -f $ST/noprop ]; then
    setprop wlan.driver.status ok 2>/dev/null
    log "wlan.driver.status: '$_ds' -> ok ($MOD holds $IFN)"
    _ds=ok
  fi
}

snap() {
  _sw=n; [ -e $NET/$IFN ] && _sw=y
  _sm=n; has_mod $MOD && _sm=y
  _sb=n; has_mod bcmdhd && _sb=y
  _sh=n; live hostapd && _sh=y
  _snap="$MOD=$_sm bcmdhd=$_sb $IFN=$_sw hostapd=$_sh driver.status=$_ds dongle=${DID:-none}"
}

WTAGS="WifiHW:* WifiStateMachine:* WifiService:* SoftapController:* NetworkManagementService:* WifiMonitor:* hostapd:* netd:* TetherController:*"
# once a boot, beside the rounds (it takes about 6 s)
diag() {
  rd $ST/diagboot; [ "$_r" = "$BID" ] && return 0
  echo "$BID" > $ST/diagboot
  { _f=$ST/wifi-diag.txt
    { echo "== $(date) boot $BID"; snap; echo "$_snap"
      echo "== logcat (Wi-Fi HAL, state machine, softap)"
      logcat -d -v time -s $WTAGS 2>/dev/null
      echo "== 5W core"; ls -l /data/ngcore/mods /data/ngcore/state 2>&1
      cat /data/ngcore/public/state.json 2>&1
      echo "== dmesg"; dmesg 2>/dev/null
    } > $_f.tmp 2>&1 && mv $_f.tmp $_f
    log "diagnostics saved: $_f"; } &
}
# the AP is as it should be: on, or off because the car is parked
ap_ok() { parked && return 0; if [ "$DMODE" = direct ]; then [ "$DP" = 1 ]; else live hostapd; fi; }

# wlan0 gone while our driver holds it (0.1.6): the USB dongle dropped off the bus. What the kernel, the
# stock Wi-Fi and USB services and the car's power said around it goes to the service's log folder, for
# root only (hardware addresses are in it), at most 3 a boot, the last 3 kept (drop-0 .. drop-2).
LOGD=${LOGD:-/data/nemesis/logs/$ID}
DROPN=0; WPREV=; OTHER=
dropdiag() {   # beside the rounds: the AP comes first
  [ $DROPN -lt 3 ] || return 0
  DROPN=$((DROPN + 1)); rd $ST/dropseq; case "$_r" in [0-2]) _q=$_r ;; *) _q=0 ;; esac
  echo $(((_q + 1) % 3)) > $ST/dropseq
  [ -d $LOGD ] || mkdir -p $LOGD
  { _f=$LOGD/drop-$_q.txt; up
    { echo "== $(date) boot $BID uptime ${_up}s: $IFN gone ($1)"; snap; echo "$_snap"
      echo "== car"; $CARTOOL power gear.park doors.closed
      echo "== USB devices"
      for d in $USB_SYS/*; do [ -f $d/idVendor ] || continue; rd $d/idVendor; _v=$_r; rd $d/idProduct; echo "${d##*/} $_v:$_r"; done
      echo "== logcat (Wi-Fi, USB)"; logcat -d -v time -s $WTAGS UsbHostManager:* UsbHostManagerJNI:* UsbService:* 2>/dev/null
      echo "== dmesg"; dmesg 2>/dev/null
    } > $_f.tmp 2>&1 && mv $_f.tmp $_f
    log "dongle drop diagnostics saved: $_f"; } &
}
# what 0.1.10 and older left: a marker for every boot, ten drop records every app could read
tidy() { rm -f $ST/diag.* $LOGD/drop-[3-9].txt; for _f in $LOGD/drop-*.txt; do [ ! -f $_f ] || chmod 600 $_f; done; }

round() {
  guard
  # insmod returned (even after the 15 s wait): not a hang, the marker goes
  [ -f $ST/try ] && [ -f $ST/rc ] && untry
  if [ $LOADED = 0 ]; then
    if [ -z "$DEV" ]; then
      cd_out
      [ "$WLAST" = nodongle ] || { log "waiting for a supported USB Wi-Fi dongle"; WLAST=nodongle; }
    elif stock_busy && [ $WAITED -lt 60 ]; then
      QUIET=0; WAITED=$((WAITED + 1))
      [ "$WLAST" = busy ] || { log "stock Wi-Fi busy (hostapd/wpa_supplicant): waiting"; WLAST=busy; }
    else
      QUIET=$((QUIET + 1)); WAITED=$((WAITED + 1))
      if [ $QUIET -ge 5 ] || [ $WAITED -ge 60 ]; then
        if load; then LOADED=1; else LOADED=2; fi
        up; DIAGAT=$((_up + 90))
      fi
    fi
  elif [ $LOADED = 1 ] && [ -n "$DEV" ] && [ "$DNEED" != "$MOD" ] && [ "$OTHER" != "$DID" ]; then
    OTHER=$DID; log "dongle $DID needs $DNEED, $MOD is loaded: after a restart of the head unit"
    say "다른 종류의 USB Wi-Fi 동글입니다. 재부팅하면 쓸 수 있습니다" &
  fi
  _wn=n; [ -e $NET/$IFN ] && _wn=y
  [ "$WPREV" = "$_wn" ] || DSN=0
  drvstat
  # our driver loaded and wlan0 was there on the last round, gone now: the dongle dropped
  _dropped=0; [ "$WPREV" = y ] && [ $_wn = n ] && has_mod $MOD && _dropped=1
  WPREV=$_wn
  ap_keep
  [ $_dropped = 0 ] || dropdiag "dongle ${DID:-none}"
  snap
  [ "$_snap" = "$LAST" ] || { log "$_snap"; LAST=$_snap; }
  up; [ $DIAGAT -gt 0 ] && [ $_up -ge $DIAGAT ] && { DIAGAT=0; ap_ok || diag; }
}
# to the next round: 3 s; 1 s while the driver is about to be loaded, and while the AP is wanted and not up yet
# (30 times at most). A sleep of its own, waited for: a stop of the service (TERM, KILL 0.2 s later) is heard at once.
QUICK=0
nap() {
  NAP=3
  if [ $LOADED = 0 ]; then
    # no AP of ours to stop yet. No dongle: the bus is still looked at every second (no process unless it changed),
    # a wired phone waits for its node (guard_others)
    [ -z "$DEV" ] || NAP=1
    _nn=1; while [ $_nn -lt $NAP ]; do sleep 1; guard; [ -z "$DEV" ] || return 0; _nn=$((_nn + 1)); done
    sleep 1; return 0
  elif [ "$DP" = 1 ]; then QUICK=0
  elif [ "$DMODE" = direct ] && ! parked && has_mod $MOD && [ $QUICK -lt 30 ]; then QUICK=$((QUICK + 1)); NAP=1; fi
  sleep $NAP & wait $!
}

main() {
  mkdir -p $ST
  bid
  log "start (boot $BID)"
  dclean
  trap 'dstop "service stopped"; exit 0' TERM   # nobody would look after the AP
  tidy; park_load
  [ -f $ST/bus ] || [ ! -f $BUSK ] || cat $BUSK > $ST/bus
  case "$(getprop ro.board.platform 2>/dev/null)" in
    tcc803x) ;;
    *) log "not a tcc803x head unit: this driver is built for tcc803x, idle"; while :; do sleep 3600; done ;;
  esac
  _t=; [ -f $ST/try ] && read _t < $ST/try 2>/dev/null
  SKIP=0
  if [ -n "$_t" ] && [ "$_t" != "$BID" ]; then
    log "driver: the last boot ended while the driver was being loaded: not loading this boot (next boot tries again)"
    untry; SKIP=1
  fi
  # 1. guard first, every second until Android is up
  until [ "$(getprop sys.boot_completed 2>/dev/null)" = 1 ]; do guard; sleep 1; done
  log "Android is up"
  LOADED=0; [ $SKIP = 1 ] && LOADED=2
  loaded_mod && LOADED=1 && log "driver: $MOD already loaded (service restarted)"
  QUIET=0; WAITED=0; LAST=; WLAST=; up; DIAGAT=$((_up + 180))
  while :; do
    round
    nap
  done
}

loaded_mod || pick 88x2bu
[ "$DONGLE_LIB" = 1 ] || main
