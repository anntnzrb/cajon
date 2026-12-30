#pragma once

#include <ApplicationServices/ApplicationServices.h>
#include <spawn.h>
#include <sys/types.h>

// Private macOS calls.
// `_AXUIElementGetWindow` gives an Accessibility window its window number.
// `cajon_spawn` starts a program in its own process group, and
// `responsibility_spawnattrs_setdisclaim`, which it calls, keeps macOS from counting the program
// as part of cajon. It returns 0, or the error number of the call that failed.
CF_ASSUME_NONNULL_BEGIN
AXError _AXUIElementGetWindow(AXUIElementRef element, CGWindowID *identifier);
int cajon_spawn(const char *program, const char *_Nullable option, const char *_Nullable line,
    const char *directory, pid_t *identifier);
CF_ASSUME_NONNULL_END
