// Read-only check for FA-B-07: does a running Grand Line cover the macOS menu bar?
//
//     swift native/Scripts/sample-menu-bar-windows.swift
//
// Run it with Grand Line open, on the Space you want to check. It reads the
// window server and the menu bar setting and touches no process: no launch, no
// click, no window moved. It prints
//
//   - the "Automatically hide and show the menu bar" setting, from the two
//     global defaults macOS stores it in;
//   - the Space you are on and what owns it;
//   - every Grand Line window that reaches the top 40pt of the display, with
//     its window level, alpha and Spaces;
//   - one verdict line.
//
// The menu bar is window level 24. `FullScreenMenuBarFill`'s panel is the only
// Grand Line window above it (level 25), and it may be on screen only on Grand
// Line's own full-screen Space while macOS hides the menu bar in full screen.
// Anywhere else it is an opaque bar over a visible menu bar.
//
// Space membership comes from SkyLight's `CGSCopySpacesForWindows`, which is
// private but read-only - the same calls `docs/history/24-window-and-layout.md`
// used to measure the original bug.

import CoreGraphics
import Foundation

@_silgen_name("CGSMainConnectionID") func CGSMainConnectionID() -> Int32
@_silgen_name("CGSGetActiveSpace") func CGSGetActiveSpace(_ cid: Int32) -> UInt64
@_silgen_name("CGSCopySpacesForWindows") func CGSCopySpacesForWindows(_ cid: Int32, _ mask: Int32, _ wids: CFArray) -> CFArray?
@_silgen_name("CGSCopyManagedDisplaySpaces") func CGSCopyManagedDisplaySpaces(_ cid: Int32) -> CFArray?

let menuBarLevel = 24
let cid = CGSMainConnectionID()
let activeSpace = CGSGetActiveSpace(cid)

func globalBool(_ key: String) -> Bool? {
    (CFPreferencesCopyAppValue(key as CFString, kCFPreferencesAnyApplication) as? NSNumber)?.boolValue
}

let hiddenOnDesktop = globalBool("_HIHideMenuBar") ?? false
let shownInFullScreen = globalBool("AppleMenuBarVisibleInFullscreen") ?? false
let settingName: String
switch (hiddenOnDesktop, shownInFullScreen) {
case (false, false): settingName = "In Full Screen Only"
case (true, false): settingName = "Always"
case (true, true): settingName = "On Desktop Only"
case (false, true): settingName = "Never"
}
print("Menu bar setting: \(settingName) (_HIHideMenuBar=\(hiddenOnDesktop ? 1 : 0), "
      + "AppleMenuBarVisibleInFullscreen=\(shownInFullScreen ? 1 : 0))")

// Which app owns each full-screen Space.
var spaceOwner: [UInt64: String] = [:]
var fullScreenSpaces: Set<UInt64> = []
for display in (CGSCopyManagedDisplaySpaces(cid) as? [[String: Any]]) ?? [] {
    for space in (display["Spaces"] as? [[String: Any]]) ?? [] {
        guard let id = (space["ManagedSpaceID"] as? NSNumber)?.uint64Value else { continue }
        if let tiles = (space["TileLayoutManager"] as? [String: Any])?["TileSpaces"] as? [[String: Any]] {
            spaceOwner[id] = tiles.compactMap { ($0["appName"] ?? $0["name"]) as? String }.joined(separator: " + ")
            fullScreenSpaces.insert(id)
        } else {
            spaceOwner[id] = "desktop"
        }
    }
}
let activeIsFullScreen = fullScreenSpaces.contains(activeSpace)
print("Active Space: \(activeSpace) (\(spaceOwner[activeSpace] ?? "unknown")"
      + "\(activeIsFullScreen ? ", full screen" : ""))")

func spaces(of wid: Int) -> [UInt64] {
    (CGSCopySpacesForWindows(cid, 0x7, [wid] as CFArray) as? [UInt64]) ?? []
}

let windows = (CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]]) ?? []
let ours = windows.filter { ($0[kCGWindowOwnerName as String] as? String) == "Grand Line" }
if ours.isEmpty {
    print("No Grand Line windows found. Is Grand Line running?")
    exit(2)
}

var problems: [String] = []
print("Grand Line windows on screen that reach the top 40pt:")
for window in ours {
    let bounds = window[kCGWindowBounds as String] as? [String: Double] ?? [:]
    guard (bounds["Y"] ?? .infinity) < 40, window[kCGWindowIsOnscreen as String] as? Bool == true else { continue }
    let wid = window[kCGWindowNumber as String] as? Int ?? 0
    let layer = window[kCGWindowLayer as String] as? Int ?? 0
    let alpha = window[kCGWindowAlpha as String] as? Double ?? 0
    let onScreen = window[kCGWindowIsOnscreen as String] as? Bool ?? false
    let member = spaces(of: wid)
    let onActive = member.contains(activeSpace)
    print("  wid \(wid)  level \(layer)  alpha \(alpha)  on screen \(onScreen)  "
          + "x \(Int(bounds["X"] ?? 0)) y \(Int(bounds["Y"] ?? 0)) \(Int(bounds["Width"] ?? 0))x\(Int(bounds["Height"] ?? 0))  "
          + "spaces \(member)\(onActive ? " (this Space)" : "")")
    guard layer > menuBarLevel, onScreen, onActive else { continue }
    let onOwnFullScreenSpace = activeIsFullScreen && (spaceOwner[activeSpace] ?? "").contains("Grand Line")
    if !onOwnFullScreenSpace {
        problems.append("wid \(wid) is above the menu bar on a Space that is not Grand Line's full-screen Space")
    } else if shownInFullScreen {
        problems.append("wid \(wid) is above the menu bar while the setting shows the menu bar in full screen")
    }
}

if problems.isEmpty {
    print("OK: no Grand Line window covers a visible menu bar here.")
} else {
    for problem in problems { print("PROBLEM: \(problem)") }
    exit(1)
}
