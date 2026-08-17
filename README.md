# Electric_Tractor APP demo ui
<img width="1391" height="1047" alt="T6" src="https://github.com/user-attachments/assets/a045b04f-a3f2-4293-bfe6-0334a137c28e" />

# 🚜 Smart Tractor Remote Control UI

A fully functional **remote control interface** for the Electric Tractor system — combining **joystick input**, **ZIGMO key fob safety integration**, and a **Flutter-based control dashboard**.  
This prototype allows full teleoperation, safety monitoring, and real-time visual feedback between the operator (laptop) and the tractor hardware.

---

## 🌟 Features

- 🎮 **Gamepad Joystick Integration**
  - Real-time control for steering, throttle, and camera pan/tilt.
  - Supports PS5 DualSense, Xbox, or generic USB gamepads.
  - Configurable deadzone and invert-Y settings.

- 🧠 **ZIGMO Key Fob Backup System**
  - USB-serial key fob receiver (FTDI/CH340/CP210x compatible).
  - Detects button signals (1–4) from the key fob.
  - **Button 1 → Emergency Stop** (E-STOP screen trigger).  
  - **Button 2 → Confirm Safe Reset** after inspection.
  - Real-time connection indicator in the top-right UI chip.

- 🛑 **Emergency Stop (E-STOP) System**
  - Works from both joystick or Zigmo key fob.
  - When activated:
    - Tractor UI locks out all controls.
    - Screen turns red with large “E-STOP PRESSED” warning.
    - Reset dialog appears after safety confirmation.

- 📡 **Telemetry & Status**
  - Displays:
    - Speed (mph)
    - Temperature (°C/°F)
    - Signal Link Quality (%)
    - Power & battery indicators
  - Dynamic updates every 300 ms.

- 🧭 **Steering Compass Display (Left Panel)**
  - Visual servo-angle indicator (±45° for *Road Mode*, ±90° for *Field Mode*).
  - Dual-needle view for 4-wheel steering.
  - Animated dial with color-coded safety band.

- 🖥️ **Beautiful Flutter Dashboard**
  - Responsive layout for all screen sizes.
  - Material 3 design theme with animated overlays.
  - Live controller + Zigmo status indicators.

---

## ⚙️ Hardware Used

| Component | Description |
|------------|-------------|
| **ESP32 / STM32 Controller** | Microcontroller connected to tractor systems |
| **Holybro SiK Telemetry Radio V3 (433 MHz / 915 MHz)** | Long-range bidirectional link |
| **ZIGMO USB Key Fob Module** | Backup E-STOP system over serial (COM3 @ 152000 baud) |
| **Logitech / Thrustmaster / PS5 Joystick** | Operator input device |
| **Laptop / Operator Station** | Runs the Flutter-based control UI |

---

## 🧩 Software Stack

- **Frontend:** Flutter (Material 3)
- **Serial Comm:** [`flutter_libserialport`](https://pub.dev/packages/flutter_libserialport)
- **Gamepad Input:** [`gamepads`](https://pub.dev/packages/gamepads)
- **Languages:** Dart, C++ (firmware)
- **Platform Tested:** Windows 10 / 11

---

## 🔌 Setup Instructions

1. **Install Flutter**
   ```bash
   flutter doctor
<img width="640" height="659" alt="t5" src="https://github.com/user-attachments/assets/bc278ee4-14e9-43b9-9feb-321ff980bd67" />
<img width="1572" height="744" alt="t2" src="https://github.com/user-attachments/assets/343cf204-1188-46ce-bb4a-13caed1ef33d" />
