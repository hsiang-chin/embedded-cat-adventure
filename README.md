# 貓咪大冒險 — Cat Adventure

> **嵌入式系統期末報告**  
> 結合 ESP32 實體控制器與跨平台 Flutter 的貓咪大冒險  
> Embedded Systems Final Project — Cat Adventure with ESP32 Physical Controller & Cross-Platform Flutter

---

## 目錄 / Table of Contents
- [影片介紹](影片介紹)
- [專案簡介 / Overview](#專案簡介--overview)
- [系統架構 / System Architecture](#系統架構--system-architecture)
- [硬體需求 / Hardware Requirements](#硬體需求--hardware-requirements)
- [接線圖 / Wiring Diagram](#接線圖--wiring-diagram)
- [快速開始 / Quick Start](#快速開始--quick-start)
- [目錄結構 / Repository Structure](#目錄結構--repository-structure)
- [遊戲說明 / How to Play](#遊戲說明--how-to-play)
- [技術棧 / Tech Stack](#技術棧--tech-stack)
- [素材說明 / Assets](#素材說明--assets)
- [授權 / License](#授權--license)

---

## 影片介紹
yt_link : https://www.youtube.com/watch?v=F_ox-CwzaC8
---

## 專案簡介 / Overview

### 中文

本專案以 **ESP32 開發板** 製作實體遊戲控制器，搭配以 **Flutter + Flame** 框架開發的跨平台 2D 橫向捲軸遊戲《貓咪大冒險》，透過 **WebSocket** 進行即時通訊，讓玩家可在 Android、iOS、Windows、Linux、macOS 或瀏覽器上，以真實手柄操控可愛貓咪完成冒險關卡。

### English

This project builds a **physical game controller** using an **ESP32** microcontroller paired with a cross-platform 2D side-scrolling platformer game called *Cat Adventure*, developed with **Flutter + Flame**. The controller communicates in real time over **WebSocket**, allowing players to control the cat hero on Android, iOS, Windows, Linux, macOS, or a browser using a real hardware controller.

---

## 系統架構 / System Architecture

```
┌─────────────────────────────────┐        WebSocket (ws://IP:8080)        ┌───────────────────────────────┐
│         ESP32 Controller        │ ─────────────────────────────────────> │      Flutter Game (Server)    │
│                                 │       JSON @ 20 Hz                     │                               │
│  • Joystick (ADC)               │  { joystick_x, joystick_y,             │  • Flame 2D Engine            │
│  • Jump / Crouch Buttons        │    button_jump, button_crouch,         │  • Tiled Map Renderer         │
│  • MPU-6050 Accelerometer       │    accel_x, accel_y, accel_z }         │  • Audio Engine               │
│  • WiFi STA + AP Config Mode    │                                        │  • Cross-Platform (6 targets) │
└─────────────────────────────────┘                                        └───────────────────────────────┘
         ↑
   Connect to "ESP32-Controller" Wi-Fi
   Open http://192.168.4.1/ to configure
```

---

## 硬體需求 / Hardware Requirements

| 元件 Component        | 型號 / 規格 Model / Spec           | 數量 Qty |
|-----------------------|------------------------------------|----------|
| 微控制器 MCU           | ESP32 (建議 ESP32-WROOM-32)         | 1        |
| 搖桿 Joystick          | KY-023 雙軸搖桿模組                  | 1        |
| 按鈕 Push Buttons      | 輕觸開關（帶上拉電阻）                 | 2        |
| 加速度計 Accelerometer | MPU-6050 (I2C)                     | 1        |
| 電源 Power             | USB 5V 或 LiPo 電池                  | 1        |

---

## 接線圖 / Wiring Diagram

| ESP32 GPIO | 連接元件 Connected To                |
|------------|--------------------------------------|
| GPIO 34    | Joystick VRx (ADC Channel 6)        |
| GPIO 35    | Joystick VRy (ADC Channel 7)        |
| GPIO 19    | 跳躍按鈕 Jump Button (INPUT_PULLUP)  |
| GPIO 32    | 蹲下按鈕 Crouch Button (INPUT_PULLUP)|
| GPIO 21    | MPU-6050 SDA                        |
| GPIO 22    | MPU-6050 SCL                        |
| 3.3V / GND | 各模組電源 Power for all modules     |

---

## 快速開始 / Quick Start

### 1. ESP32 韌體 / ESP32 Firmware

**環境需求 / Prerequisites:**
- [ESP-IDF v5.x](https://docs.espressif.com/projects/esp-idf/en/stable/esp32/get-started/index.html)
- CMake ≥ 3.16

```bash
cd esp32-firmware

# 設定目標晶片 / Set target chip
idf.py set-target esp32

# 編譯 / Build
idf.py build

# 燒錄 / Flash (取代 /dev/ttyUSB0 為你的序列埠)
idf.py -p /dev/ttyUSB0 flash monitor
```

**首次設定 WiFi / First-time WiFi Setup:**
1. 開機後 ESP32 會廣播 AP：`ESP32-Controller`（無密碼）
2. 連接該 WiFi，開啟瀏覽器前往 `http://192.168.4.1/`
3. 掃描並選擇你的 WiFi，輸入密碼及 Flutter 遊戲主機 IP
4. 儲存後自動重啟並連線

---

### 2. Flutter 遊戲 / Flutter Game

**環境需求 / Prerequisites:**
- [Flutter SDK](https://flutter.dev/docs/get-started/install) ≥ 3.11
- Dart SDK ^3.11.5

```bash
cd flutter-game

# 安裝依賴 / Install dependencies
flutter pub get

# 執行（選擇目標平台）/ Run (choose target platform)
flutter run                   # 連接的裝置 / connected device
flutter run -d windows        # Windows
flutter run -d linux          # Linux
flutter run -d chrome         # 瀏覽器 / Browser (Web 模式不支援 WebSocket 伺服器)
```

**確認伺服器 IP / Find Server IP:**  
啟動遊戲後，進入主選單 → **遊戲設定** 查看本機 IP（預設 Port: `8080`），將此 IP 填入 ESP32 設定頁面。

---

## 目錄結構 / Repository Structure

```
cat-adventure/
├── README.md
├── LICENSE
├── esp32-firmware/          # ESP32 韌體 / ESP32 Firmware (ESP-IDF)
│   ├── CMakeLists.txt
│   ├── sdkconfig            # ESP-IDF 板級設定
│   ├── dependencies.lock    # 元件版本鎖定
│   └── main/
│       ├── main.c           # 主程式：WiFi / WebSocket / 感測器
│       ├── setup_page.h     # 嵌入式 WiFi 設定 Web UI
│       ├── CMakeLists.txt
│       └── idf_component.yml
└── flutter-game/            # Flutter 遊戲 / Flutter Game
    ├── pubspec.yaml
    ├── lib/
    │   ├── main.dart                    # 入口、選單、覆蓋層
    │   ├── game/
    │   │   ├── mario_game.dart          # 遊戲主類別
    │   │   ├── mario_world.dart         # 關卡世界
    │   │   ├── input_controller.dart    # 輸入狀態管理
    │   │   └── game_state.dart          # 遊戲狀態機
    │   ├── components/
    │   │   ├── player.dart              # 貓咪玩家
    │   │   ├── rat.dart                 # 老鼠敵人
    │   │   ├── potion.dart              # 藥水道具
    │   │   ├── fireball.dart            # 火球技能
    │   │   ├── door.dart                # 出口大門
    │   │   ├── solid_platform.dart      # 碰撞平台
    │   │   └── hud.dart                 # 抬頭顯示器
    │   └── services/
    │       ├── websocket_server.dart    # WebSocket 伺服器（Port 8080）
    │       └── game_sounds.dart         # 音效服務
    └── assets/
        └── tiles/                       # 地圖、精靈與音效素材
```

---

## 遊戲說明 / How to Play

### 控制器操作 / Controller Inputs

| 動作 Action            | 控制器 Controller Input  | 鍵盤備用 Keyboard Fallback |
|------------------------|--------------------------|---------------------------|
| 左右移動 Move L/R      | 搖桿 X 軸 Joystick X     | ← / →                     |
| 跳躍 Jump              | A 鈕（跳躍鍵）Jump Btn   | Space / ↑                 |
| 蹲下 Crouch            | B 鈕（蹲下鍵）Crouch Btn | ↓ / S                     |
| 選單導航 Menu Navigate | 搖桿 Y 軸 Joystick Y     | ↑ / ↓                     |
| 確認 Confirm           | A 鈕 Jump Btn            | Enter                     |
| 返回 Back              | B 鈕 Crouch Btn          | Escape                    |

### 遊戲目標 / Objective

操控貓咪在橫向關卡中前進，踩踏老鼠敵人、蒐集魔法藥水補充生命，抵達出口大門即可過關！

Guide the cat hero through the side-scrolling level — stomp on rats, collect magic potions to restore health, and reach the exit door to clear the stage!

---

## 技術棧 / Tech Stack

### ESP32 韌體

| 技術 | 說明 |
|------|------|
| ESP-IDF v5.x | Espressif 官方開發框架 |
| FreeRTOS | 即時作業系統（多工、事件群組）|
| esp_websocket_client | WebSocket 客戶端 |
| esp_http_server | 嵌入式 HTTP 設定伺服器 |
| esp_adc (oneshot) | ADC 搖桿讀取 |
| i2c_master | MPU-6050 I2C 通訊 |
| NVS Flash | WiFi 設定持久化儲存 |
| cJSON | JSON 序列化 |

### Flutter 遊戲

| 技術 | 說明 |
|------|------|
| Flutter 3.x | 跨平台 UI 框架 |
| Flame 1.37 | 2D 遊戲引擎 |
| flame_tiled 3.x | Tiled 地圖編輯器整合 |
| audioplayers 6.x | 跨平台音效播放 |
| dart:io WebSocket | 原生 WebSocket 伺服器 |

---

## 素材說明 / Assets

所有遊戲視覺素材（貓咪精靈、老鼠動畫、地圖圖塊、道具圖示）均由 **Google Gemini** 生成。  
All game visual assets (cat sprite, rat animations, map tiles, item icons) were generated by **Google Gemini**.

---

## 授權 / License

本專案以 [MIT License](LICENSE) 授權開源。  
This project is open-source under the [MIT License](LICENSE).

```
MIT License — Copyright (c) 2026
```
