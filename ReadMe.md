---
page_type: sample
description: "Fork of Microsoft's GNSS UMDF sample driver with PowerShell-based emulation controls. Emulates user-defined static coordinates and provides install/start/stop/location management."
languages:
- cpp
- powershell
products:
- windows
- windows-wdk
---

# GNSS UMDF Emulator – Fixed Coordinate Fork with Management Scripts

This repository is a **fork** of the [Microsoft GNSS UMDF Sample Driver](https://github.com/microsoft/Windows-driver-samples/tree/main/gnss).

The original driver returned a random or placeholder fake location.  
This fork:
- Returns a **user‑defined static coordinate** (latitude, longitude, altitude).
- Provides **PowerShell scripts** for easy installation, control, and live coordinate changes.
- Works with Windows Location APIs, Maps app, and any geolocation‑dependent software.

## Key Changes from Original Microsoft Sample

| Original Behavior | This Fork |
|------------------|------------|
| Fake hardcoded location (random/placeholder) | User‑defined static coordinate |
| No runtime coordinate change | Live coordinate update via IOCTL |
| Manual driver testing only | Interactive menu for install/start/stop/status |
| No external tooling | `GnssEmulator.bat` + `GnssEmulator.ps1` |

## Repository Structure
├── gnssUmdf/ # Driver source (based on Microsoft sample)
├── scripts/
│ ├── GnssEmulator.ps1 # Main PowerShell menu
│ └── tools/ # Optional: devgen.exe, devcon.exe
├── GnssEmulator.bat # Launcher (auto‑elevates to Administrator)
└── README.md

## Prerequisites

- Windows 10/11 (x64)
- [WDK for Windows 10/11](https://developer.microsoft.com/en-us/windows/hardware/windows-driver-kit) + Visual Studio
- **Test signing enabled** (option 5 in the menu, followed by reboot) – *or* use a production certificate

## Quick Start

### 1. Build the driver
Open the solution in Visual Studio and build for **x64** (Debug or Release).

### 2. Launch the management menu
Right‑click `GnssEmulator.bat` → **Run as Administrator**  
(If not elevated, the script will auto‑request elevation.)

### 3. Menu options
1. **Option 1** – Install driver
2. **Option 2** – Start emulator
3. **Option 3** – Stop emulator
4. **Option 4** – Show status
5. **Option 5** – Enable test signing (reboot required)
6. **Option 6** – Set location coordinates
7. **Option 7** – Uninstall driver
0. **Option 0** – Exit


**Typical workflow:**
1. **Option 5** – Enable test signing (one time, reboot required)
2. **Option 1** – Install the driver (installs certificate, adds driver package, creates root device)
3. **Option 2** – Start the emulator
4. **Option 6** – Set your desired coordinates (e.g., `51.5085`, `-0.1257` for Greenwich)
5. **Option 4** – Verify status

### 4. Test with Windows apps
- Open **Maps** app → click "Show my location" – the map should center on your emulated coordinates.
- Use the **Geolocation API sample** from Microsoft.

## Management Script Features

### `GnssEmulator.ps1` (PowerShell)

- **Installs the driver**  
  Locates the built driver package (`gnssUmdf.inf`, `.dll`, `.cat`), installs the WDK test certificate to `Root` and `TrustedPublisher`, adds the driver to the store, and creates a root enumerated device (`Root\gnssUmdf`).

- **Starts / stops the emulator**  
  Uses `Enable-PnpDevice` / `Disable-PnpDevice` to control the driver state.

- **Sets live coordinates**  
  Sends a custom IOCTL (`0x00222000`) to the driver to update latitude/longitude/altitude without reloading.

- **Shows status**  
  Displays test signing state, installed driver packages, device presence, and current emulated coordinates.

- **Uninstalls cleanly**  
  Removes the device node and deletes the driver package from the driver store.

### `GnssEmulator.bat` (Batch launcher)

- Checks for Administrator privileges.
- Launches the PowerShell script in an elevated window if needed.
- Preserves the console window after script execution.

## Technical Details

### Custom IOCTLs

The driver implements two private IOCTLs for runtime coordinate management:

| IOCTL | Value      | Purpose |
|-------|------------|---------|
| `IoctlSetLocation` | `0x00222000` | Update emulated location |
| `IoctlGetLocation` | `0x00222004` | Read current location |

The `GnssEmulatorLocation` structure (40 bytes) contains:
- `Latitude` (double)
- `Longitude` (double)
- `Altitude` (double)
- `AccuracyMeters` (uint32)

### Default Coordinates

If no coordinates are explicitly set, the driver uses:
- **Latitude:** 51.5085 N (Greenwich, London)
- **Longitude:** -0.1257 W

### Driver Package Detection

The script searches for built driver files in:
- `gnssUmdf\bin\x64\Release\gnssUmdf\`
- `gnssUmdf\bin\x64\Debug\gnssUmdf\`
- Parent directories containing `*.cat` + `*.inf` + `gnssUmdf.dll`

## Troubleshooting

| Problem | Solution |
|---------|----------|
| `pnputil /add-driver` fails with `0x800B0109` | Install test certificate (option 5 → reboot) |
| Device not created | Run `devgen /add /bus ROOT /hardwareid Root\gnssUmdf` manually or use option 1 again |
| `CreateFile` fails with error 2 | Driver not started – use option 2 first |
| `DeviceIoControl(SET)` fails | Ensure driver is started and you have Administrator rights |
| Windows Location Services not showing location | Enable **Location Services** in Windows Settings → Privacy → Location |

## Uninstall

Use **option 7** in the menu. It will:
1. Stop the device
2. Remove the device node(s)
3. Delete the driver package from the driver store

## Acknowledgments

- Based on the [original Microsoft GNSS UMDF Sample Driver](https://github.com/microsoft/Windows-driver-samples/tree/main/gnss)
- Modified for coordinate emulation with PowerShell management

## Resources

- [GNSS driver design guide for Windows 10](https://docs.microsoft.com/windows-hardware/drivers/gnss/gnss-driver-design-guide-for-windows-10)
- [GNSS DDI reference](https://docs.microsoft.com/windows-hardware/drivers/ddi/gnssdriver/)
- [Windows Driver Kit documentation](https://docs.microsoft.com/windows-hardware/drivers)