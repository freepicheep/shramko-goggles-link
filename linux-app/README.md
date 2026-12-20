# Shramko Goggles Link — Linux (`linux-app`)

Native Swift CLI for Linux built on `../core` (`GogglesCore`).

## Requirements

- `libusb-1.0-0` (loaded dynamically at runtime via `dlopen("libusb-1.0.so.0")`)
- `adb` (`android-tools-adb` / `android-sdk-platform-tools`)
- `ffmpeg` (for X11 `x11grab` or `--capture test`)
- On Wayland (`--capture pipewire`): `gstreamer1.0-tools` + `gstreamer1.0-pipewire`

## Install udev rule (one time, no root needed afterwards)

```bash
sudo cp linux-app/70-dji-goggles.rules /etc/udev/rules.d/
sudo udevadm control --reload-rules && sudo udevadm trigger
```

## Build & Run

```bash
swift build --package-path linux-app -c release
./linux-app/.build/release/goggles-link detect
./linux-app/.build/release/goggles-link run --capture auto --fps 100 --mbit 30
./linux-app/.build/release/goggles-link bridge                  # DJI Goggles Integra
./linux-app/.build/release/goggles-link bridge --goggles2-consent  # DJI Goggles 2 (experimental)
```
