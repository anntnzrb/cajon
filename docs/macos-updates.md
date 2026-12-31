# Handle a new macOS

Follow this page when Apple releases a macOS or a beta, or when an update broke cajon. It is written so that an agent can do all of it, except for the steps under [What needs a person](#what-needs-a-person).

[macos.yml](../.github/workflows/macos.yml) reads Apple's list every day. It opens an issue for each new version, such as `macOS 27.4`, and adds a comment for each new build. A version that worked as a beta gets its issue opened again for the final build.

## Steps

1. Test the version in the first of these places that has it. If none has it yet, do step 2 and leave the issue open.

   - The machines of GitHub, some weeks after a release. Run the window tests there, and read which macOS they had:

     ```bash
     gh workflow run ci.yml
     gh run view RUN --log | grep -A 2 "Operating System"
     ```

   - A Mac that already has it. The tests open windows of their own for a minute, and leave the others alone:

     ```bash
     swift run window-tests
     cajon doctor
     ```

2. Read [what Apple changed](#where-to-look) in the parts that [cajon uses](#what-cajon-uses).
3. If a test fails, or a person reports a problem, find the call that failed. `cajon diagnostics` has the macOS build, the problems, and the last calls with their results. The table below says where each call is.
4. Correct cajon. Add a test that fails without the correction. If older versions of macOS 27 need the old behavior, choose with `if #available`.
5. Run every check, change the version, and push, as [Publish a release](release.md) explains. Homebrew then has it.
6. Correct this page if it was wrong, and write in the issue what you tested. Close it.

The machines of GitHub run one macOS 27, which is often older than the one that people have. So a green CI says nothing about a new version. The first line of its [image description](https://github.com/actions/runner-images/blob/main/images/macos/xcode-27-arm64-Readme.md) says which one it is.

## What cajon uses

| Part of macOS | Calls | Code | When it breaks |
| --- | --- | --- | --- |
| Permission to control windows | `AXIsProcessTrusted`, `AXIsProcessTrustedWithOptions` | `Runner.swift`, `PermissionWindow.swift` | `cajon doctor` reports `no_permission` or `apps_not_allowed`. The window with the steps names buttons of System Settings, so compare them |
| Reading and moving windows | `AXUIElementCreateApplication`, `AXUIElementCreateSystemWide`, `AXUIElementSetMessagingTimeout`, `AXUIElementCopyAttributeValue`, `AXUIElementSetAttributeValue`, `AXUIElementPerformAction`, `AXUIElementGetTypeID`, `AXValueCreate`, `AXValueGetValue`, `AXValueGetTypeID`, and the attribute `AXFullScreen`, which has no public name | `Accessibility.swift` | Windows stay where they are. `cajon events --debug` shows the failed calls. Test: `switchingShowsOnlyTheActiveWorkspace` |
| Reports from apps | `AXObserverCreate`, `AXObserverAddNotification`, `AXObserverGetRunLoopSource` | `Accessibility.swift` | A new window is missing until the next command. Test: `openedAndClosedWindowsAreNoticed` |
| Number of a window, **private** | `_AXUIElementGetWindow` | `MacPrivate` | cajon does not start, or finds no window. Every window test fails |
| Position of the windows | `CGWindowListCreateDescriptionFromArray` | `System.swift` | `cajon doctor` reports `windows_misplaced`. Test: `aHundredSwitchesLeaveEveryWindowInPlace` |
| Parked windows | macOS leaves a window alone when one point of it is on screen | `Manager.swift` | Hidden windows come back. Test: `aHundredSwitchesLeaveEveryWindowInPlace` |
| Cover of the parked windows | macOS tells an app that its window is not visible when an opaque window covers it | `ParkedCover.swift` | Apps keep drawing in closed workspaces. Test: `aParkedWindowIsCovered`, in `swift run window-tests displays` |
| Displays | `CGGetActiveDisplayList`, `CGDisplayBounds`, `CGDisplayCreateUUIDFromDisplayID`, `NSScreen.cgDirectDisplayID` | `System.swift` | Windows go to the wrong display. Tests: `swift run window-tests displays`, which CI also runs |
| Shortcuts | `InstallEventHandler`, `RegisterEventHotKey` | `Shortcuts.swift` | `cajon doctor` reports `shortcuts_refused`, or a shortcut does nothing. Test: `aShortcutRunsItsCommand` |
| Secure Input and the lock screen | `IsSecureEventInputEnabled`, `CGSessionCopyCurrentDictionary` with the undocumented `kCGSSessionSecureInputPID` and `CGSSessionScreenIsLocked` | `System.swift` | `cajon doctor` does not name the app that blocks the shortcuts, or windows are wrong after an unlock |
| Stage Manager | `GloballyEnabled` in the undocumented settings `com.apple.WindowManager` | `System.swift` | `cajon doctor` does not report `stage_manager` |
| Programs of the person, **private** | `responsibility_spawnattrs_setdisclaim` | `MacPrivate` | cajon does not start, or `init` gets its permission. Test: `scripts/test-homebrew.sh`, only in CI |
| Login item | `SMAppService` | `LoginItem.swift` | cajon does not start at login. Test: `scripts/test-homebrew.sh`, only in CI |
| Other window managers | Key-value observation of `NSWorkspace.runningApplications`, `proc_listallpids`, `proc_name` | `Runner.swift`, `System.swift` | cajon does not wait for the other one. One without AppKit is noticed only once a minute |
| Keyboard layout in the diagnostics | `TISCopyCurrentKeyboardLayoutInputSource`, `TISGetInputSourceProperty` | `Diagnostics.swift` | Only that line is wrong |

A test compares this table with the code, so a new call needs a place here.

## What usually breaks

The history of other window managers says where to look first:

- **Permissions.** macOS 27.3 renamed the setting for apps like cajon, and added steps to it, and [AeroSpace had to adapt](https://github.com/nikitabobko/AeroSpace/discussions/2403). The call that asked for the permission shows nothing since then, [with or without its new option for all apps](https://winpin.app/posts/macos-27-3-override-permission-measured). A permission from before the update stays.
- **Shortcuts.** macOS 15 [refused shortcuts with only Option on purpose](https://developer.apple.com/forums/thread/763878), and a later version allowed them again.
- **Private calls and native Spaces.** yabai changes a program of Apple, and its [changelog](https://github.com/asmvik/yabai/blob/master/CHANGELOG.md) has a correction for almost every version. cajon uses neither, except for the two private calls above. Keep it that way.

## Where to look

| Source | What it has |
| --- | --- |
| [Releases of Apple](https://developer.apple.com/news/releases/) | Every version and beta, also as [RSS](https://developer.apple.com/news/releases/rss/releases.rss) |
| [Release notes of macOS](https://developer.apple.com/documentation/macos-release-notes) | What Apple says that it changed. Add `.md` to read a page as text: `https://developer.apple.com/tutorials/data/documentation/macos-release-notes/macos-27_3-release-notes.md` |
| The headers in the newest SDK | New options, with `API_AVAILABLE`. Start with `AXUIElement.h` in the folder from `xcrun --show-sdk-path` |
| [ipsw-diffs](https://github.com/blacktop/ipsw-diffs) | The differences between two builds, also of the private parts. Some builds are missing |
| Issues of [AeroSpace](https://github.com/nikitabobko/AeroSpace/issues), [yabai](https://github.com/asmvik/yabai/issues), and [rift](https://github.com/acsandmann/rift/issues) | What people see on a beta. Search for the version |
| [Developer forums](https://developer.apple.com/forums/) | Answers from engineers of Apple |

## What needs a person

- **To allow cajon to control windows.** Only a person can do this on their Mac. The window tests control only their own windows, so they need no permission.
- **To update the Mac.** Then run `cajon doctor`.
