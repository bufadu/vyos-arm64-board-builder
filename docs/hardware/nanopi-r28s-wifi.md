# NanoPi R28S Wi-Fi (AIC8800D80): how to add it

Status: **not built**. The R28S images have no Wi-Fi and no Bluetooth. This
page records what adding Wi-Fi takes, so it can be done later without redoing
the investigation (November 2026, VyOS kernel 6.18.65).

Bluetooth is out of scope on purpose: VyOS has no Bluetooth CLI, and using it
would need BlueZ (`btattach`, `bluetoothd`) in the image.

## Why it is not in the image

- The AIC8800D80 has **no mainline driver**. The only maintained one is
  Radxa's packaging of the AICSemi vendor driver,
  [radxa-pkg/aic8800](https://github.com/radxa-pkg/aic8800) (GPL-2 driver
  source, firmware in the same release).
- The builder's rule is that it does not download or build third-party
  Wi-Fi drivers ([extended-network-drivers.md](../extended-network-drivers.md)).
  Adding this one is an explicit, R28S-only exception to that rule.
- The VyOS kernel sets `CONFIG_MODULE_SIG_FORCE=y`. A module built later on
  the router, or with another key, does not load. The driver must be built
  during the board build, against the board's kernel build tree, so that
  `modules_install` signs it with that build's key.

## Hardware

From FriendlyElec's `rk3528-nanopi-rev03.dts` (vendor kernel):

| Item | Value |
|---|---|
| Chip | AICSemi AIC8800D80 (Wi-Fi 6 + BT 5.3), SDIO vendor ID `0xc8a1` |
| Wi-Fi bus | `sdio0` (`mmc@ffc10000`), 4-bit, up to 150 MHz, SDR104 |
| I/O voltage | 1.8 V (`vcc_1v8` in the mainline R28S tree) |
| Power/reset | GPIO1_C2, active low, through `mmc-pwrseq-simple` |
| Bluetooth | H4 on `uart2` (M1 pins with RTS/CTS), wake on GPIO1_B4 |

## Pinned source

Release `5.0+git20260123.5f7be68d-11` (2026-11-09):

| File | SHA-256 |
|---|---|
| `aic8800-sdio-dkms_5.0+git20260123.5f7be68d-11_all.deb` | `896bfab2f8e9228b027cf717f88d0fecd3579bc6d0962075490568e63f92f779` |
| `aic8800-firmware_5.0+git20260123.5f7be68d-11_all.deb` | `b8e6d136ad31ac653d363fc48e5c62c85d7b9009daddfdecec1483eea17ca67a` |

Inside them:
- driver: `usr/src/aic8800-sdio-<version>/SDIO/driver_fw/driver/aic8800/`
  (modules `aic8800_bsp`, `aic8800_fdrv`, `aic8800_btlpm`). It already has
  6.16/6.17 API guards (`timer_container_of`, `set_wiphy_params` with
  `radio_idx`); whether it builds on 6.18 has **not** been tried;
- firmware: `lib/firmware/aic8800_fw/SDIO/aic8800D80/`. The driver looks for
  it under `/lib/firmware/aic8800_fw/SDIO` (`CONFIG_AIC_FW_PATH` in
  `aic8800_bsp/Makefile`). It is not in `linux-firmware`, so the builder's
  firmware stager will not find it on its own.

## Steps

1. **Device tree.** Add to `rk3528-nanopi-r28s.dts`
   (`profiles/base-hardware/kernel-patches/nanopi-r28s/0006-…`):

   ```dts
   / {
   	sdio_pwrseq: sdio-pwrseq {
   		compatible = "mmc-pwrseq-simple";
   		pinctrl-names = "default";
   		pinctrl-0 = <&wifi_reg_on_l>;
   		post-power-on-delay-ms = <50>;
   		reset-gpios = <&gpio1 RK_PC2 GPIO_ACTIVE_LOW>;
   	};
   };

   &pinctrl {
   	wifi {
   		wifi_reg_on_l: wifi-reg-on-l {
   			rockchip,pins = <1 RK_PC2 RK_FUNC_GPIO &pcfg_pull_none>;
   		};
   	};
   };

   &sdio0 {
   	bus-width = <4>;
   	cap-sd-highspeed;
   	cap-sdio-irq;
   	disable-wp;
   	keep-power-in-suspend;
   	max-frequency = <150000000>;
   	mmc-pwrseq = <&sdio_pwrseq>;
   	no-mmc;
   	no-sd;
   	non-removable;
   	sd-uhs-sdr104;
   	vmmc-supply = <&vcc_3v3>;
   	vqmmc-supply = <&vcc_1v8>;
   	status = "okay";
   };
   ```

   Then check that `dmesg` shows a new SDIO card and
   `/sys/bus/sdio/devices/*/vendor` reads `0xc8a1`, before any driver work.

2. **Fetch.** A small script (for example
   `tools/board-drivers/aic8800-fetch.sh`) downloads the two `.deb` files
   above, checks their SHA-256, and extracts them (`ar x`, then
   `tar xf data.tar.*`) into `cache/`. Only for `BOARD=nanopi-r28s`.

3. **Build and sign.** In `build.sh`, right after the `modules_install` of
   the board kernel (around "Installing stripped kernel modules...") and
   before firmware staging, for the R28S only:

   ```bash
   make -C "${kernel_source}" O="${kbuild_out}" ARCH=arm64 \
       CROSS_COMPILE="${cross}" LOCALVERSION="${kernel_localversion}" \
       M="${aic8800_src}" modules
   make -C "${kernel_source}" O="${kbuild_out}" ARCH=arm64 \
       CROSS_COMPILE="${cross}" LOCALVERSION="${kernel_localversion}" \
       M="${aic8800_src}" INSTALL_MOD_PATH="${modules_out}" \
       INSTALL_MOD_STRIP=1 INSTALL_MOD_DIR=updates modules_install
   ```

   `aic8800_src` is the extracted `SDIO/driver_fw/driver/aic8800`. Its top
   `Makefile` defaults to building against the running kernel
   (`CONFIG_PLATFORM_UBUNTU`, `KDIR=/lib/modules/$(uname -r)/build`), but
   with `-C … M=…` Kbuild only reads its `obj-` lines. `cfg80211` is already
   a module in the VyOS kernel. Then check that `modinfo` on the installed
   `.ko` files shows a signature (`sig_id`, `signer`), and that `depmod`
   runs over the final module tree, as for the other modules.

4. **Firmware.** Copy `aic8800_fw/SDIO/aic8800D80/` (and the small common
   files in `aic8800_fw/SDIO/` the driver opens, if any) to
   `/lib/firmware/aic8800_fw/SDIO/` in the image, next to the board's other
   firmware.

5. **Driver options.** Radxa/Armbian use, for this chip family,
   `options aic8800_fdrv_sdio aicwf_dbg_level=0 custregd=0 ps_on=0` (module
   name without the `_sdio` suffix when built as above). `ps_on=0` turns
   power save off, which suits an access point.

6. **Tests to write.** `tests/test-common-firstboot.sh` style: the checksum
   is enforced, only the R28S gets the modules and firmware, other boards
   are unchanged.

## Checks on the board

- the module loads (`aic8800_bsp` loads the firmware, then `aic8800_fdrv`
  creates `wlan0`);
- `iw list` shows AP among the supported interface modes;
- VyOS:
  `set interfaces wireless wlan0 type access-point`, `ssid`, `channel`,
  `security wpa`, a bridge or address, then a client connects and passes
  traffic. VyOS drives the radio through `hostapd`/nl80211; the AIC
  full-MAC driver's AP support with hostapd is the main unknown;
- regulatory domain (`set system wireless country-code fr`) is honoured;
- warm `reboot` and power cycle still bring `wlan0` back;
- `add system image` keeps the modules (they must be in the ISO, not added
  on the router).
