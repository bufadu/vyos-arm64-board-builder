#!/bin/sh
# Drive board LEDs from NIC link and traffic (netdev trigger), for boards
# whose RJ45 jacks have no LEDs. NET_LEDS in the board network profile pairs
# each LED with a NIC device, so the binding follows the NIC whatever name
# VyOS gives it. Called from udev on NIC add/rename and LED add; idempotent.
set -u

BOARD_NETWORK="${VYOS_ARM64_BOARD_NETWORK:-/usr/share/vyos-arm64-board-builder/board-network.env}"
SYSFS="${VYOS_ARM64_SYSFS:-/sys}"
CMDLINE="${VYOS_ARM64_CMDLINE:-/proc/cmdline}"

[ -r "$BOARD_NETWORK" ] || exit 0
NET_LEDS=""
. "$BOARD_NETWORK"
[ -n "$NET_LEDS" ] || exit 0

# Boot with vyos_arm64.net_leds=0 to leave the LEDs alone.
case " $(cat "$CMDLINE" 2>/dev/null) " in
    *" vyos_arm64.net_leds=0 "*) exit 0 ;;
esac

# Triggers built as modules are not autoloaded. heartbeat serves the LEDs
# whose device tree default trigger it is (SYS).
/sbin/modprobe -q ledtrig-netdev 2>/dev/null || true
/sbin/modprobe -q ledtrig-heartbeat 2>/dev/null || true

iface_for_device() {
    for NET in "$SYSFS"/class/net/*; do
        [ -e "$NET/device" ] || continue
        if [ "$(basename "$(readlink -f "$NET/device")")" = "$1" ]; then
            basename "$NET"
            return 0
        fi
    done
    return 1
}

STATUS=0
for PAIR in $NET_LEDS; do
    LED="$SYSFS/class/leds/${PAIR%%=*}"
    DEVICE="${PAIR#*=}"
    [ -d "$LED" ] || continue
    IFACE="$(iface_for_device "$DEVICE")" || continue

    if ! grep -q '\[netdev\]' "$LED/trigger"; then
        echo netdev > "$LED/trigger" || { STATUS=1; continue; }
    fi
    # The trigger follows renames by itself, but a later interface taking
    # the old name would steal the LED: always write the current name.
    if [ "$(cat "$LED/device_name")" != "$IFACE" ]; then
        echo "$IFACE" > "$LED/device_name" || STATUS=1
    fi
    for MODE in link rx tx; do
        [ "$(cat "$LED/$MODE")" = 1 ] || echo 1 > "$LED/$MODE" || STATUS=1
    done
done

exit "$STATUS"
