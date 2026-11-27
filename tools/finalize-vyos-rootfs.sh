#!/usr/bin/env bash
set -euo pipefail

USAGE="Usage: $0 <board> <rootfs> [tailscale yes|no] [network yes|no] [profile] [kvm yes|no] [kvm-provider] [capture-backend] [hid-capability]"

BOARD="${1:?$USAGE}"
ROOTFS="${2:?$USAGE}"
TAILSCALE_SUBNET_ROUTER="${3:-no}"
EXTENDED_NETWORK="${4:-no}"
BUILD_PROFILE="${5:-base}"
KVM_OVER_IP="${6:-no}"
KVM_HARDWARE_PROVIDER="${7:-disabled}"
KVM_CAPTURE_BACKEND="${8:-disabled}"
KVM_HID_GADGET="${9:-no}"
KIOSK_F="${10:-no}"
RECEIVER_G="${11:-no}"
PRINT_SERVER_E="${12:-no}"
SIGNAGE_I="${13:-no}"
[[ "$SIGNAGE_I" == yes || "$SIGNAGE_I" == no ]] || exit 1
[[ "$PRINT_SERVER_E" == yes || "$PRINT_SERVER_E" == no ]] || exit 1
[[ "$RECEIVER_G" == yes || "$RECEIVER_G" == no ]] || exit 1
[[ "$KIOSK_F" == yes || "$KIOSK_F" == no ]] || exit 1

case "${TAILSCALE_SUBNET_ROUTER,,}" in
    1|true|yes|y|on|enabled) TAILSCALE_SUBNET_ROUTER=yes ;;
    0|false|no|n|off|disabled) TAILSCALE_SUBNET_ROUTER=no ;;
    *)
        echo "ERROR: invalid Tailscale profile value: $TAILSCALE_SUBNET_ROUTER" >&2
        exit 1
        ;;
esac

case "${KVM_OVER_IP,,}" in
    1|true|yes|y|on|enabled) KVM_OVER_IP=yes ;;
    0|false|no|n|off|disabled) KVM_OVER_IP=no ;;
    *) echo "ERROR: invalid KVM-over-IP value: $KVM_OVER_IP" >&2; exit 1 ;;
esac

case "${EXTENDED_NETWORK,,}" in
    1|true|yes|y|on|enabled) EXTENDED_NETWORK=yes ;;
    0|false|no|n|off|disabled) EXTENDED_NETWORK=no ;;
    *)
        echo "ERROR: invalid Extended Network value: $EXTENDED_NETWORK" >&2
        exit 1
        ;;
esac

[[ "$BUILD_PROFILE" =~ ^[a-z0-9]+(-[a-z0-9]+)*$ ]] || {
    echo "ERROR: invalid build profile: $BUILD_PROFILE" >&2
    exit 1
}

for value in "$KVM_HARDWARE_PROVIDER" "$KVM_CAPTURE_BACKEND"; do
    [[ "$value" =~ ^[a-z0-9]+([+._-][a-z0-9]+)*$ ]] || {
        echo "ERROR: invalid KVM hardware metadata: $value" >&2
        exit 1
    }
done
[[ "$KVM_HID_GADGET" =~ ^(yes|no|runtime)$ ]] || {
    echo "ERROR: invalid KVM HID capability: $KVM_HID_GADGET" >&2
    exit 1
}

case "${EXTENDED_NETWORK}:${TAILSCALE_SUBNET_ROUTER}:${KVM_OVER_IP}" in
    no:no:no) EXPECTED_PROFILE=base ;;
    yes:no:no) EXPECTED_PROFILE=network ;;
    no:yes:no) EXPECTED_PROFILE=tailscale ;;
    yes:yes:no) EXPECTED_PROFILE=network-tailscale ;;
    no:no:yes) EXPECTED_PROFILE=kvm ;;
    yes:no:yes) EXPECTED_PROFILE=network-kvm ;;
    no:yes:yes) EXPECTED_PROFILE=tailscale-kvm ;;
    yes:yes:yes) EXPECTED_PROFILE=network-tailscale-kvm ;;
esac

if [[ "$PRINT_SERVER_E" == yes ]]; then
    [[ "$EXPECTED_PROFILE" != base ]] || EXPECTED_PROFILE=""
    EXPECTED_PROFILE="${EXPECTED_PROFILE:+${EXPECTED_PROFILE}-}print"
fi

if [[ "$KIOSK_F" == yes ]]; then
    [[ "$EXPECTED_PROFILE" != base ]] || EXPECTED_PROFILE=""
    EXPECTED_PROFILE="${EXPECTED_PROFILE:+${EXPECTED_PROFILE}-}kiosk"
fi

if [[ "$RECEIVER_G" == yes ]]; then
    [[ "$EXPECTED_PROFILE" != base ]] || EXPECTED_PROFILE=""
    EXPECTED_PROFILE="${EXPECTED_PROFILE:+${EXPECTED_PROFILE}-}receiver"
fi

if [[ "$SIGNAGE_I" == yes ]]; then
    [[ "$KIOSK_F" == yes ]] || { echo "ERROR: signage requires kiosk" >&2; exit 1; }
    EXPECTED_PROFILE="${EXPECTED_PROFILE}-signage"
fi

[[ "$BUILD_PROFILE" == "$EXPECTED_PROFILE" ]] || {
    echo "ERROR: build profile '$BUILD_PROFILE' does not match selected features; expected '$EXPECTED_PROFILE'" >&2
    exit 1
}

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PAYLOAD="$ROOT/tools/common-firstboot"

[[ -d "$ROOTFS" && -d "$PAYLOAD" ]] || {
    echo "ERROR: common VyOS rootfs input is incomplete" >&2
    exit 1
}

STAGE_DIR="$ROOTFS/usr/local/share/vyos-arm64-firstboot"
SBIN_DIR="$ROOTFS/usr/local/sbin"
UNIT_DIR="$ROOTFS/etc/systemd/system"
WANTS_DIR="$UNIT_DIR/timers.target.wants"

install -d -m 0755 "$STAGE_DIR" "$SBIN_DIR" "$UNIT_DIR" "$WANTS_DIR"

PROFILE_DIR="$ROOTFS/usr/share/vyos-arm64-board-builder"
install -d -m 0755 "$PROFILE_DIR"
python3 - "$PROFILE_DIR/profile.json" "$BOARD" "$BUILD_PROFILE" \
    "$EXTENDED_NETWORK" "$TAILSCALE_SUBNET_ROUTER" "$KVM_OVER_IP" \
    "$KVM_HARDWARE_PROVIDER" "$KVM_CAPTURE_BACKEND" "$KVM_HID_GADGET" "$KIOSK_F" "$RECEIVER_G" "$PRINT_SERVER_E" "$SIGNAGE_I" <<'PY'
import json
from pathlib import Path
import sys

output, board, profile, network, tailscale, kvm, provider, capture, hid, kiosk, receiver, print_server, signage = sys.argv[1:]
Path(output).write_text(json.dumps({
    "schema": 2,
    "architecture": "arm64",
    "board": board,
    "profile": profile,
    "features": {
        "extended_network": network == "yes",
        "tailscale_subnet_router": tailscale == "yes",
        "kvm_over_ip": kvm == "yes",
        **({"signage_i": True} if signage == "yes" else {}),
        **({"print_server_e": True} if print_server == "yes" else {}),
        **({"kiosk_f": True} if kiosk == "yes" else {}),
        **({"receiver_g": True} if receiver == "yes" else {}),
    },
    "kvm": {
        "hardware_provider": provider,
        "capture_backend": capture,
        "hid_gadget": hid,
    },
}, indent=2) + "\n")
PY

# Only registered A+B images receive a channel. Extended profiles stay manual.
rm -f "$PROFILE_DIR/update-channel.json"
if [[ "$BUILD_PROFILE" == network && -f "$ROOT/profiles/update-channels/$BOARD.json" ]]; then
    install -m 0644 "$ROOT/profiles/update-channels/$BOARD.json" "$PROFILE_DIR/update-channel.json"
fi

MULTI_USER_WANTS_DIR="$UNIT_DIR/multi-user.target.wants"
install -d -m 0755 "$MULTI_USER_WANTS_DIR"

# Optional first-boot WAN/LAN roles for boards whose ports differ by bus.
rm -f "$PROFILE_DIR/board-network.env"
if [[ -f "$ROOT/profiles/board-network/$BOARD.env" ]]; then
    install -m 0644 "$ROOT/profiles/board-network/$BOARD.env" "$PROFILE_DIR/board-network.env"
fi

# Opt-in stable MACs for NICs without a factory address (STABLE_MAC=yes).
rm -f "$SBIN_DIR/vyos-arm64-stable-mac.sh" \
    "$ROOTFS/etc/udev/rules.d/64-vyos-arm64-stable-mac.rules" \
    "$ROOTFS/etc/systemd/network/64-vyos-arm64-stable-mac.link"
if grep -qx 'STABLE_MAC=yes' "$PROFILE_DIR/board-network.env" 2>/dev/null; then
    install -m 0755 "$PAYLOAD/vyos-arm64-stable-mac.sh" "$SBIN_DIR/vyos-arm64-stable-mac.sh"
    install -d -m 0755 "$ROOTFS/etc/udev/rules.d" "$ROOTFS/etc/systemd/network"
    install -m 0644 "$PAYLOAD/64-vyos-arm64-stable-mac.rules" "$ROOTFS/etc/udev/rules.d/64-vyos-arm64-stable-mac.rules"
    install -m 0644 "$PAYLOAD/64-vyos-arm64-stable-mac.link" "$ROOTFS/etc/systemd/network/64-vyos-arm64-stable-mac.link"
fi

# Opt-in board LEDs for NIC link/traffic, for RJ45 jacks without LEDs (NET_LEDS=).
rm -f "$SBIN_DIR/vyos-arm64-net-leds.sh" \
    "$ROOTFS/etc/udev/rules.d/99-vyos-arm64-net-leds.rules"
if grep -q '^NET_LEDS=..' "$PROFILE_DIR/board-network.env" 2>/dev/null; then
    install -m 0755 "$PAYLOAD/vyos-arm64-net-leds.sh" "$SBIN_DIR/vyos-arm64-net-leds.sh"
    install -d -m 0755 "$ROOTFS/etc/udev/rules.d"
    install -m 0644 "$PAYLOAD/99-vyos-arm64-net-leds.rules" "$ROOTFS/etc/udev/rules.d/99-vyos-arm64-net-leds.rules"
fi

for script in \
    ap-dhcp-wan-setup.sh \
    dhcp-wan-ssh-setup.sh \
    modem-connect.sh \
    set-locales.sh
do
    install -m 0755 \
        "$PAYLOAD/$script" \
        "$STAGE_DIR/$script"
done

# Orange Pi helper shares the image/update finalizer.
if [[ "$BOARD" == orangepi5-plus ]]; then
    install -m 0755 "$PAYLOAD/setup-lan-ap-bridge.sh" "$STAGE_DIR/setup-lan-ap-bridge.sh"
fi

install -m 0644 "$PAYLOAD/set-utf8-locale.py" "$STAGE_DIR/set-utf8-locale.py"
python3 "$PAYLOAD/set-utf8-locale.py" "$ROOTFS"
install -m 0644 "$PAYLOAD/setup-transaction.sh" "$STAGE_DIR/setup-transaction.sh"
install -m 0644 "$PAYLOAD/modem-services.sh" "$STAGE_DIR/modem-services.sh"
install -m 0644 "$PAYLOAD/modem-native-wwan.sh" "$STAGE_DIR/modem-native-wwan.sh"
install -m 0644 "$PAYLOAD/vyos-modem-restore.service" "$UNIT_DIR/vyos-modem-restore.service"
ln -sfn ../vyos-modem-restore.service "$MULTI_USER_WANTS_DIR/vyos-modem-restore.service"

install -m 0755 "$PAYLOAD/vyos-arm64-setup-links.sh" "$SBIN_DIR/vyos-arm64-setup-links.sh"
install -m 0644 "$PAYLOAD/vyos-arm64-setup-links.service" "$UNIT_DIR/vyos-arm64-setup-links.service"
ln -sfn ../vyos-arm64-setup-links.service "$MULTI_USER_WANTS_DIR/vyos-arm64-setup-links.service"

install \
    -m 0755 \
    "$PAYLOAD/vyos-arm64-dhcp-wan-firstboot-wrapper.sh" \
    "$SBIN_DIR/vyos-arm64-dhcp-wan-firstboot-wrapper.sh"

install \
    -m 0755 \
    "$PAYLOAD/grow-persistence.sh" \
    "$SBIN_DIR/vyos-arm64-grow-persistence.sh"

if [[ "$TAILSCALE_SUBNET_ROUTER" == "yes" ]]; then
    install -m 0755 \
        "$PAYLOAD/tailscale-readiness.sh" \
        "$SBIN_DIR/vyos-arm64-tailscale-readiness"

    install -m 0755 \
        "$PAYLOAD/tailscale-wrapper.sh" \
        "$SBIN_DIR/tailscale"
fi

if [[ "$KVM_OVER_IP" == "yes" ]]; then
    install -m 0755 \
        "$PAYLOAD/kvm-over-ip-readiness.sh" \
        "$SBIN_DIR/vyos-arm64-kvm-readiness"
    install -m 0755 \
        "$PAYLOAD/vyos-kvm-gadget" \
        "$SBIN_DIR/vyos-kvm-gadget"

    KVM_GADGET_PROVIDER_SOURCE="$ROOT/profiles/kvm-hardware/runtime/${KVM_HARDWARE_PROVIDER}.env"
    # Same media provider does not imply the same physical gadget port.
    if [[ "$KVM_HARDWARE_PROVIDER" == rk3588-synopsys-hdmirx && "$BOARD" != rock-5b ]]; then
        KVM_GADGET_PROVIDER_SOURCE="$ROOT/profiles/kvm-hardware/runtime/${BOARD}/${KVM_HARDWARE_PROVIDER}.env"
        [[ -f "$KVM_GADGET_PROVIDER_SOURCE" ]] || {
            echo "ERROR: missing board-specific USB gadget routing for $BOARD" >&2
            exit 1
        }
    fi
    if [[ -f "$KVM_GADGET_PROVIDER_SOURCE" ]]; then
        install -m 0644 \
            "$KVM_GADGET_PROVIDER_SOURCE" \
            "$PROFILE_DIR/kvm-gadget-provider.env"
    elif [[ "$KVM_HID_GADGET" == "yes" ]]; then
        echo "ERROR: KVM provider '${KVM_HARDWARE_PROVIDER}' claims HID gadget support" >&2
        echo "ERROR: but has no runtime gadget routing: $KVM_GADGET_PROVIDER_SOURCE" >&2
        exit 1
    fi

    install -d -m 0750 "$ROOTFS/config/kvm-over-ip"
fi

for unit in \
    vyos-arm64-dhcp-wan-firstboot.service \
    vyos-arm64-dhcp-wan-firstboot.timer
do
    install -m 0644 "$PAYLOAD/$unit" "$UNIT_DIR/$unit"
done

install -m 0644 \
    "$PAYLOAD/vyos-arm64-grow-persistence.service" \
    "$UNIT_DIR/vyos-arm64-grow-persistence.service"

if [[ "$TAILSCALE_SUBNET_ROUTER" == "yes" ]]; then
    install -m 0644 \
        "$PAYLOAD/vyos-arm64-tailscaled.service" \
        "$UNIT_DIR/vyos-arm64-tailscaled.service"
fi

ln -sfn \
    ../vyos-arm64-dhcp-wan-firstboot.timer \
    "$WANTS_DIR/vyos-arm64-dhcp-wan-firstboot.timer"

ln -sfn \
    ../vyos-arm64-grow-persistence.service \
    "$MULTI_USER_WANTS_DIR/vyos-arm64-grow-persistence.service"

if [[ "$TAILSCALE_SUBNET_ROUTER" == "yes" ]]; then
    ln -sfn \
        ../vyos-arm64-tailscaled.service \
        "$MULTI_USER_WANTS_DIR/vyos-arm64-tailscaled.service"
fi

echo "Installed common first-boot DHCP/SSH helpers for $BOARD"

# Hardware-tested native E52C identity fallback; keep other boards unchanged.
if [[ "$BOARD" == "radxa-e52c" ]]; then
    python3 "$ROOT/tools/patch-vyos-board-identity.py" --rootfs "$ROOTFS"
fi

# Preserve native syslog startup order during initial timezone application.
python3 "$ROOT/tools/patch-vyos-syslog-start.py" --rootfs "$ROOTFS"

# Native early hostname setup precedes vyos-hostsd and its /etc/hosts update.
python3 "$ROOT/tools/patch-vyos-hostname-resolution.py" --rootfs "$ROOTFS"

# A virtual-media backing ISO is held by the kernel until gadget teardown.
# Release it before /config and the live persistence filesystem are unmounted.
if [[ "$KVM_OVER_IP" == yes ]]; then
    install -m 0644 "$PAYLOAD/vyos-kvm-gadget-cleanup.service" "$UNIT_DIR/vyos-kvm-gadget-cleanup.service"
    ln -sfn ../vyos-kvm-gadget-cleanup.service "$MULTI_USER_WANTS_DIR/vyos-kvm-gadget-cleanup.service"
fi
