# Base A hardware selection: independent of network and application profiles.
# Paths are repository-relative. Unknown boards retain DT/model derivation.
board_hardware_select() {
    local board="$1"
    BOARD_BASE_CONFIG=""
    BOARD_BASE_READY=""
    BOARD_BASE_MODULES=""
    BOARD_BASE_PATCHES=""
    BOARD_PERIPHERAL_PATCHES=""
    case "$board" in
        rock-5b|orangepi5-plus)
            BOARD_BASE_CONFIG="profiles/base-hardware/${board}.config"
            BOARD_BASE_READY="profiles/base-hardware/${board}-ready.config"
            BOARD_BASE_PATCHES="profiles/base-hardware/kernel-patches/rk3588-synopsys-hdmirx"
            ;;
    esac
    if [[ "$board" == rock-5b ]]; then
        BOARD_BASE_MODULES="profiles/base-hardware/rock-5b-modules.txt"
        BOARD_PERIPHERAL_PATCHES="profiles/base-hardware/kernel-patches/rock-5b"
    fi
    if [[ "$board" == orangepi5-plus ]]; then
        BOARD_BASE_MODULES="profiles/base-hardware/orangepi5-plus-modules.txt"
        BOARD_PERIPHERAL_PATCHES="profiles/base-hardware/kernel-patches/orangepi5-plus"
    fi
    if [[ "$board" == nanopi-r3s-lts ]]; then
        BOARD_PERIPHERAL_PATCHES="profiles/base-hardware/kernel-patches/nanopi-r3s-lts"
    fi
    if [[ "$board" == nanopi-r28s ]]; then
        BOARD_BASE_CONFIG="profiles/base-hardware/nanopi-r28s.config"
        BOARD_PERIPHERAL_PATCHES="profiles/base-hardware/kernel-patches/nanopi-r28s"
    fi
}
