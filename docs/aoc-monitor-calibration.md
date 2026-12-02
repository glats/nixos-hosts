# AOC monitor DDC calibration (t14 desk)

Settings applied with `ddcutil` on 2026-11-30. Address monitors by I2C bus, not by display number, because display numbers shift between runs.

| Bus | Monitor | Notes |
| --- | --- | --- |
| `/dev/i2c-8` | AOC 2470W (DP-3) | DDC drops intermittently |
| `/dev/i2c-9` | AOC 24P1W1 (DP-5) | Unchanged from original |
| `/dev/i2c-13` | LEN G24-10 (DP-4) | Reference monitor |

## AOC 2470W (calibrated)

| Setting | VCP | Value |
| --- | --- | --- |
| Brightness | 10 | 100 |
| Contrast | 12 | 50 |
| Color preset | 14 | 0x0b (User 1) |
| Gain red / green / blue | 16 / 18 / 1A | 50 / 49 / 50 |
| Black level red / green / blue | 6C / 6E / 70 | 50 / 50 / 50 |

Apply:

```sh
nix shell nixpkgs#ddcutil -c sudo ddcutil --bus 8 setvcp 14 0x0b
for c in 10:100 12:50 16:50 18:49 1A:50 6C:50 6E:50 70:50; do
  sudo ddcutil --bus 8 setvcp "${c%:*}" "${c#*:}"
done
```

Set the preset to User 1 first. In the sRGB and 6500 K presets the monitor rejects gain, brightness and contrast writes (`DDCRC_VERIFY`).

## AOC 24P1W1 (original values, untouched)

Brightness 90, contrast 50, preset 6500 K (0x05), gain 30 / 32 / 50, black level 80 / 80 / 80.

## Recovering a dead DDC link

If `ddcutil` reports `DDC communication failed`, power the output off and on:

```sh
hyprctl dispatch dpms off DP-3; sleep 8; hyprctl dispatch dpms on DP-3
```

## Findings

- The 2470W exposes no saturation or gamma control over DDC; the remaining washed-out look is a panel limit.
- `ddcutil` needs the `i2c-dev` kernel module; `linux/system/hardware/ddc.nix` enables `hardware.i2c`.
- Settings persist in the monitor, so they survive reboots without a service.
