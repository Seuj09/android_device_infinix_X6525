#!/bin/sh
# Post-reboot Wi-Fi diagnostic capture for Infinix Smart 8 (X6525 / sc2355).
# Run right after a fresh reboot BEFORE toggling Wi-Fi OFF/ON (via ADB on host
# or directly from a rooted Android/Termux shell).

if command -v adb >/dev/null 2>&1 && [ ! -e /system/bin/getprop ]; then
    adb wait-for-device </dev/null
    if [ "$(adb shell id -u </dev/null 2>/dev/null | tr -d '\r')" != "0" ]; then
        adb root </dev/null 2>/dev/null
        sleep 2
        adb wait-for-device </dev/null
    fi
    shrun() { printf '%s\n' "$1" | adb shell sh -s 2>&1; }
    shroot() {
        if [ "$(adb shell id -u </dev/null 2>/dev/null | tr -d '\r')" = "0" ]; then
            printf '%s\n' "$1" | adb shell sh -s 2>&1
        elif adb shell "su 0 id" </dev/null >/dev/null 2>&1; then
            printf '%s\n' "$1" | adb shell su 0 sh -s 2>&1
        else
            echo "[needs root]"
        fi
    }
else
    shrun() {
        if [ "$(id -u)" = "0" ]; then
            printf '%s\n' "$1" | sh -s 2>&1
        elif su 0 id </dev/null >/dev/null 2>&1; then
            printf '%s\n' "$1" | su 0 sh -s 2>&1
        else
            printf '%s\n' "$1" | sh -s 2>&1
        fi
    }
    shroot() { shrun "$1"; }
fi

echo "=== 1. UPTIME, WIFI/WCN PROPS & SERVICES ==="
shrun '
uptime
getprop | grep -iE "wlan|wifi|wcn|connmgr|supplicant|country|all\.modules\.ready|sys\.boot_completed" | sort
'

echo "=== 2. WLAN0 / PHY0 / REGDOM / RFKILL ==="
shroot '
ip -br link show wlan0 2>&1
for f in /sys/class/net/wlan0/operstate /sys/class/net/wlan0/address /sys/class/ieee80211/phy0/macaddress /sys/module/cfg80211/parameters/ieee80211_regdom /sys/class/rfkill/rfkill*/name /sys/class/rfkill/rfkill*/state; do
    [ -r "$f" ] && printf "%s = %s\n" "$f" "$(cat "$f" 2>/dev/null)"
done
command -v iw >/dev/null 2>&1 && iw reg get 2>&1
'

echo "=== 3. CMD WIFI STATUS & DUMPSYS WIFI STATE ==="
shrun '
timeout 5 cmd wifi status 2>&1
timeout 5 cmd wifi get-country-code 2>&1
timeout 5 dumpsys wifi 2>&1 | grep -iE "WifiController|ActiveModeWarden|ConcreteClientModeManager|WifiCountryCode|mDriverCountryCode|mTelephonyCountryCode|mDefaultCountryCode|mWifiEnabled|ScanResults|SupplicantState|ClientModeImpl|WifiNative|hal|mLastScan" | head -n 80
'

echo "=== 4. EARLY BOOT LOGCAT (WIFI / SUPPLICANT / WCN / CONNMGR) ==="
shrun '
timeout 5 logcat -d -b main,system -v threadtime | grep -iE "WifiService|WifiVendorHal|WifiNative|WifiCountryCode|WifiScanning|Wificond|Supplicant|wpa_supplicant|halutil|WifiChip|WifiIface|connmgr|sprd_wcn|wcn" | head -n 160
'

echo "=== 5. DMESG (WCN / SPRDWL / WLAN / REGDOM / INSMOD) ==="
shroot '
dmesg | grep -iE "wcn_probe|start_marlin|stop_marlin|sprdwl|sprd-wlan|wlan0|reg_notify|REGDOM|WIFI_CMD_|init\.insmod|wcn_bsp|sprd_wlan_combo|loopcheck_ack" | grep -vE "wcn_sipc_chn|WCN BASE: \[wcn_sipc|beacon" | tail -n 120
'
