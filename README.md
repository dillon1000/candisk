# CanDisk

CanDisk is a macOS disk space visualizer for finding large folders and files. It scans a disk or folder, shows an interactive radial map, and lets you collect items to move to the Trash.

## Requirements

- macOS 14 or later

## Install

1. Download `CanDisk-<version>-macOS.zip` from the latest GitHub Release.
2. Unzip it.
3. Move `CanDisk.app` to Applications.
4. Open CanDisk.

If macOS blocks the app because it was downloaded from the internet, Control-click `CanDisk.app`, choose Open, then confirm.

## Scanning

- Choose a local disk to scan your Mac.
- Choose a folder scan to inspect a specific directory.
- Use the map or list to drill into large folders.
- Drag files or folders into the collector, then move collected items to the Trash when ready.

## Full Disk Access

Some macOS folders are protected. To include more locations in scans:

1. Open System Settings.
2. Go to Privacy & Security > Full Disk Access.
3. Enable CanDisk.
4. Quit and reopen CanDisk.

## Administrator Scan

Administrator scans use a privileged helper so protected system areas can be scanned with progress and cancellation. Free GitHub builds are ad-hoc signed and not notarized, so macOS may not enable the bundled helper. Use normal scans with Full Disk Access for the broadest coverage in those builds.
