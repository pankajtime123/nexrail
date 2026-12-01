# StickyWindowTabs

A lightweight, native macOS floating tab bar that stays sticky across every Desktop and Full-Screen Space—giving you clickable tabs for all your **Mission Control Spaces**, **Full-Screen Apps**, and **Open Windows**.

---

## Why StickyWindowTabs?

By default, macOS hides your Spaces behind Mission Control (`Ctrl + Up`) and groups all windows of an app behind a single Dock icon. **StickyWindowTabs** keeps a sleek frosted-glass tab bar floating on screen so you can see every Space and window at a glance and jump straight to it with one click.

---

## Key Features

- **Spaces & Full-Screen Tabs (Default Mode)**
  - Displays every Desktop (`Desktop 1`, `Desktop 2`, …) and Full-Screen App Space in exact Mission Control order.
  - Distinguishes between multiple full-screen windows of the same app (e.g., two separate full-screen VS Code projects) using each window's title.
  - Shows a live window count badge on each Desktop tab and highlights your currently active Space.
- **Sticky Everywhere — Even in Full-Screen**
  - Uses a non-activating floating panel (`canJoinAllSpaces` + `fullScreenAuxiliary`) so clicking tabs never steals focus unexpectedly and the bar stays accessible inside Full-Screen apps.
- **Draggable Anywhere on Screen**
  - Grab the 6-dot **drag grip** on the left (or any empty background/padding on the bar) and drag it anywhere across any monitor.
  - Your custom position is saved automatically across restarts and tab updates.
  - **Double-click the drag grip** (or choose **Reset Bar Position** in the menu bar / Preferences) to snap it back to top-center.
- **3 Switchable Modes**
  - **Spaces & Full-Screen**: Shows all Desktops and Full-Screen Spaces (best for Mission Control workflows).
  - **Current Space Windows**: Shows every individual window open on the active Desktop (with hover `×` close button and minimized window indicators).
  - **Spaces + Windows**: Shows Spaces on the left and current-Space windows on the right.
- **Quick Search & Right-Click Actions**
  - Click the **magnifying glass (`🔍`)** to filter tabs by window title or app name (press **Return** to switch to the first match, **Esc** to close).
  - Right-click any **Space tab** to **Switch**, **Rename Space…** (e.g., `Dev`, `Research`, `Comms`), **Reset Space Name**, or **Exit Full Screen**.
  - Right-click any **Window tab** to **Focus**, **Minimize/Restore**, **Close**, **Hide App**, **Exclude App from Bar**, or **Quit App**.

---

## Build & Install

### Requirements
- macOS 13.0 (Ventura) or later
- Swift / Xcode Command Line Tools (`swift --version`)

### Build & Install to `/Applications`

```bash
chmod +x scripts/build-app.sh
./scripts/build-app.sh
rm -rf /Applications/StickyWindowTabs.app
cp -R build/StickyWindowTabs.app /Applications/
open /Applications/StickyWindowTabs.app
```

---

## First-Time Setup & Permissions

1. **Grant Accessibility Permission**
   - On first launch, click **Enable Access** on the right side of the bar (or **Grant Accessibility Access…** in the menu bar icon).
   - Toggle **StickyWindowTabs** ON in **System Settings → Privacy & Security → Accessibility**.
   - This lets StickyWindowTabs read full-screen window titles across Spaces and raise specific windows directly.
   - *Tip for developers rebuilding from source*: Because `build-app.sh` uses ad-hoc signing (`codesign --sign -`), rebuilding changes the binary's signature hash. If macOS still asks for access after a rebuild, run:
     ```bash
     tccutil reset Accessibility com.stickywindowtabs.app
     ```
     and re-enable it once in System Settings.

2. **(Optional) Enable Mission Control Desktop Shortcuts for Empty Desktops**
   - If you switch to an **empty** Desktop (e.g., `Desktop 2` with 0 windows), macOS's private Space-switch API can occasionally ignore empty transitions unless Mission Control shortcuts are enabled.
   - Go to **System Settings → Keyboard → Keyboard Shortcuts → Mission Control** and enable **Switch to Desktop 1**, **Switch to Desktop 2**, etc. StickyWindowTabs will automatically use them as a fallback when needed.

---

## Tips for the Best Workflow

- **Name Your Desktops**: Right-click `Desktop 1` or `Desktop 2` → **Rename Space…** to label them by workflow (e.g., `Code`, `Browser`, `Personal`).
- **Position It Where You Prefer**: Drag the bar to the top corner, bottom above the Dock, or onto a secondary monitor—double-click the 6-dot grip anytime to re-center at the top.
- **Use Compact Mode for More Tabs**: Toggle **Compact Mode** from the menu bar icon or **Preferences…** (`⌘,`) and adjust **Max Tab Width** if you keep 8+ Spaces or windows open.
- **Hide Noise Apps**: Right-click any noisy app's window tab → **Exclude [App] from Bar**. You can restore excluded apps anytime in **Preferences…**.
- **Hide / Show Quickly**: Click the `⌃` chevron on the right end of the bar to tuck it away, and bring it back anytime from the menu bar icon (`macwindow.on.rectangle`).

---

## Project Structure

```text
StickyWindowTabs/
├── Package.swift
├── README.md
├── scripts/
│   └── build-app.sh
└── Sources/
    └── StickyWindowTabs/
        ├── StickyWindowTabsApp.swift
        ├── Models/
        │   ├── SpaceItem.swift
        │   └── WindowItem.swift
        ├── Services/
        │   ├── AppSettings.swift
        │   ├── SkyLightBridge.swift
        │   ├── SpaceManager.swift
        │   └── WindowManager.swift
        └── UI/
            ├── FloatingBarController.swift
            ├── SettingsView.swift
            ├── TabBarView.swift
            ├── VisualEffectView.swift
            └── WindowDragArea.swift
```
