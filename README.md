<p align="center">
  <img src="assets/icon.png" alt="MacTemp App Icon" width="128" height="128" />
</p>

<h1 align="center">MacTemp</h1>

<p align="center">
  <strong>Lightweight, native macOS menu bar monitor for Apple Silicon temperatures, CPU/GPU load, memory, battery power, and top processes — no <code>sudo</code> required.</strong>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-13.0%2B-blue?logo=apple" alt="macOS 13.0+" />
  <img src="https://img.shields.io/badge/Apple%20Silicon-M1%20%7C%20M2%20%7C%20M3%20%7C%20M4-black?logo=apple" alt="Apple Silicon" />
  <img src="https://img.shields.io/badge/Swift-5-orange?logo=swift" alt="Swift 5" />
  <img src="https://img.shields.io/badge/License-MIT-green" alt="MIT License" />
</p>

---

## Screenshots

| Overview | Details | Clean | Settings |
| :---: | :---: | :---: | :---: |
| <img src="assets/screenshot-overview.png" alt="Overview Tab" width="210" /> | <img src="assets/screenshot-details.png" alt="Details Tab" width="210" /> | <img src="assets/screenshot-clean.png" alt="Clean Tab" width="210" /> | <img src="assets/screenshot-settings.png" alt="Settings Tab" width="210" /> |

---

## Features

### Real-Time Thermal Monitoring (No `sudo` Required)
* **CPU Temperature** — Live average & max die temperature via `IOKit` HID thermal sensors (`PMU tdie*`) with a 60-sample sparkline chart
* **GPU, SSD & Battery Temperatures** — Individual tiles for GPU/SoC (`PMU2 tdie*`), SSD (`NAND`), and Battery (`gas gauge`)
* **All Thermal Sensors** — Full scrollable list of 30+ hardware temperature sensors
* **Fan Speed (RPM)** — Automatically displayed via `AppleSMC` on Macs with fans, and hidden on fanless MacBook Air models
* **Thermal & Power Badges** — Live macOS thermal state (`Normal`, `Warm`, `Hot`, `Critical`) and **Low Power Mode** indicator

### System Performance & Power
* **Per-Core CPU Visualizer** — Real-time bar chart separating Efficiency cores (`E1–E4`) and Performance cores (`P1–P4`)
* **GPU Utilization (%)** — Live GPU load via `IOAccelerator`
* **Memory & Pressure** — Used vs. total RAM, Swap usage, and macOS Memory Pressure (`Normal` / `Warning` / `Critical`)
* **Disk & Network** — Free SSD space, live download/upload speeds (`↓` / `↑`), Wi-Fi signal quality, and 1-click **Copy Local IP**
* **Battery & Power Draw** — Charge %, charging status, real-time **Watts**, battery health %, cycle count, and estimated time remaining

### Disk Cleaner (Quick Clean + Admin Deep Clean)
* **Free Disk & Cleanable Overview** — Shows live free disk space, used capacity, and total scannable junk/cache size
* **Quick Clean (No Password)** — Selectively scan and clean User App Caches (`~/Library/Caches`), App Logs (`~/Library/Logs`), Trash (`~/.Trash`), Developer Caches (Homebrew, npm, pnpm, yarn, pip, Xcode DerivedData, SwiftPM, CocoaPods), and Old Installers (`.dmg` / `.pkg` in `~/Downloads`)
* **Deep Clean (Admin)** — Optional macOS native Administrator password prompt for strictly whitelisted system maintenance: System Caches (`/Library/Caches`), System & Crash Logs (`/Library/Logs`, `DiagnosticMessages`), System Temp Files (`/private/var/tmp`), and **Flush DNS Cache**
* **Safe & Confirmed** — Inline confirmation before deleting, skips protected/in-use files gracefully, and reports exact freed space

### Controls & Quality of Life
* **Top 5 CPU Processes** — Spot what is heating up your Mac, with inline **Quit / Force Quit** confirmation and a shortcut to **Activity Monitor**
* **Customizable Menu Bar** — Choose between `Temp`, `Temp + CPU`, `Temp + RAM`, or `Temp + Net`, with optional **Dynamic Alert Color** (orange ≥ 70°C, red ≥ alert threshold)
* **High Temperature Alerts** — Native macOS notifications when CPU exceeds your chosen threshold (`75°C`–`90°C`)
* **CSV Temperature Logger** — Record timestamped temperature, load, memory, and wattage logs to `~/Documents/MacTempLogs/`
* **Launch at Login** — Native `SMAppService` toggle directly in Settings

---

## Requirements

* **macOS 13.0 (Ventura)** or later
* **Apple Silicon** (M1 / M2 / M3 / M4)
* **Xcode Command Line Tools** (`xcode-select --install`) to build from source

---

## Build & Install

```bash
git clone https://github.com/rizko-d/MacTemp.git
cd MacTemp
chmod +x build.sh
./build.sh
open /Applications/MacTemp.app
```

> **Note:** `build.sh` compiles the SwiftUI app directly with `swiftc`, generates `AppIcon.icns`, packages `MacTemp.app`, signs it ad-hoc, and installs it to `/Applications/MacTemp.app`. If your Command Line Tools SDK path differs from `MacOSX26.5.sdk`, update `SDK_PATH` in `build.sh` (e.g. `xcrun --show-sdk-path`).

---

## Project Structure

```text
MacTemp/
├── Sources/
│   ├── MacTempApp.swift          # SwiftUI MenuBarExtra entry point
│   ├── Models.swift              # Data models & formatters
│   ├── SensorReader.swift        # IOKit HID, IOAccelerator, Mach, SMC, CoreWLAN readers
│   ├── TempMonitor.swift         # Observable state, alerts, CSV logger, Launch at Login
│   ├── DiskCleaner.swift         # Safe Quick Clean & Admin Deep Clean engine
│   └── MenuBarPopoverView.swift  # Native 4-tab popover UI & sparkline chart
├── Scripts/
│   └── generate_icon.swift       # Procedural AppIcon.icns generator
├── assets/
│   ├── icon.png
│   ├── screenshot-overview.png
│   ├── screenshot-details.png
│   ├── screenshot-clean.png
│   └── screenshot-settings.png
├── build.sh                      # Build, bundle, sign, and install script
├── LICENSE                       # MIT License
└── README.md
```

---

## License

This project is licensed under the **MIT License** — see the [LICENSE](LICENSE) file for details.
