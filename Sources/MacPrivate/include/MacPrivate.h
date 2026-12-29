#pragma once

#include <ApplicationServices/ApplicationServices.h>

// The only private macOS call. It gives an Accessibility window its window number.
CF_ASSUME_NONNULL_BEGIN
AXError _AXUIElementGetWindow(AXUIElementRef element, CGWindowID *identifier);
CF_ASSUME_NONNULL_END
