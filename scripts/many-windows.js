#!/usr/bin/env -S osascript -l JavaScript
// Creates 300 windows that nobody sees, for two minutes. A Mac that a person uses has that many,
// and a machine of CI has 12, so work that grows with them would not show there.
ObjC.import("AppKit");
$.NSApplication.sharedApplication.setActivationPolicy($.NSApplicationActivationPolicyProhibited);
const windows = Array.from({ length: 300 }, () =>
  $.NSWindow.alloc.initWithContentRectStyleMaskBackingDefer(
    $.NSMakeRect(0, 0, 10, 10), 0, $.NSBackingStoreBuffered, false));
$.NSRunLoop.currentRunLoop.runUntilDate($.NSDate.dateWithTimeIntervalSinceNow(120));
windows.length;
