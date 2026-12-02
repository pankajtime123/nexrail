# Nexrail

A lightweight, native macOS floating tab rail that stays sticky across every Desktop and Full-Screen Space—giving you clickable tabs for all your **Mission Control Spaces**, **Full-Screen Apps**, and **Open Windows**.

---

## Download & Install

No coding or Terminal setup required:

1. Download **`Nexrail.dmg`** (or **`Nexrail-macOS.zip`**) from the **[Latest Release](https://github.com/pankajtime123/nexrail/releases/latest)**.
2. Open `Nexrail.dmg` and drag **Nexrail** into the **Applications** folder.
3. Open **Nexrail** from **Applications** (or Spotlight).

> **If macOS warns that Nexrail cannot be verified:**
> Go to **System Settings → Privacy & Security**, scroll down, and click **Open Anyway** next to *Nexrail* (or run `xattr -cr /Applications/Nexrail.app` once in Terminal).

---

## First-Time Setup

1. **Grant Accessibility Permission**
   - Click **Enable Access** on the right side of the floating bar (or **Grant Accessibility Access…** from the menu bar icon).
   - Turn ON **Nexrail** in **System Settings → Privacy & Security → Accessibility**.
   - This lets Nexrail read full-screen window titles across Spaces and switch straight to any Space or window.

2. **(Optional) Enable Desktop Shortcuts for Empty Desktops**
   - If you switch to an **empty** Desktop (e.g., `Desktop 2` with 0 open windows), enable **Switch to Desktop 1**, **Switch to Desktop 2**, etc. in **System Settings → Keyboard → Keyboard Shortcuts → Mission Control** so Nexrail can use them as an automatic fallback.

---

## Features

- **Spaces & Full-Screen Tabs (Default)**
  - Lists every Desktop (`Desktop 1`, `Desktop 2`, …) and Full-Screen App Space in Mission Control order.
  - Shows each app's icon and window title (separating multiple full-screen windows of the same app).
  - Displays a live window count badge on each Desktop and highlights the active Space.
- **Sticky Everywhere — Even in Full-Screen**
  - Floats cleanly above windows across all Spaces and Full-Screen apps without stealing focus.
- **Draggable Anywhere on Screen**
  - Grab the 6-dot **drag grip** on the left (or any empty space on the bar) to move Nexrail anywhere across any monitor.
  - Position is saved automatically. **Double-click the drag grip** (or click **Reset Bar Position** in the menu bar / Preferences) to return to top-center.
- **3 Switchable Modes**
  - **Spaces & Full-Screen**: All Desktops and Full-Screen Spaces.
  - **Current Space Windows**: Every individual window open on the current Desktop (with hover `×` close button and minimized indicators).
  - **Spaces + Windows**: Both together on one bar.
- **Quick Search & Right-Click Actions**
  - Click **🔍** to filter tabs by name or app (press **Return** to jump to the top match, **Esc** to close).
  - Right-click any **Space tab** to **Switch**, **Rename Space…** (e.g., `Code`, `Browser`, `Chat`), **Reset Space Name**, or **Exit Full Screen**.
  - Right-click any **Window tab** to **Focus**, **Minimize/Restore**, **Close**, **Hide App**, **Exclude App from Bar**, or **Quit App**.

---

## Tips for the Best Workflow

- **Rename Your Desktops**: Right-click `Desktop 1` or `Desktop 2` → **Rename Space…** to label them by task.
- **Compact Mode**: Enable **Compact Mode** from the menu bar icon (`macwindow.on.rectangle`) or **Preferences…** (`⌘,`) if you keep many Spaces open.
- **Hide / Show Anytime**: Click the `⌃` chevron on the right of the bar to hide it, and reopen it from the menu bar icon.
