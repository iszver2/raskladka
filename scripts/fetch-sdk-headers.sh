#!/usr/bin/env bash
# Копирует с Мака заголовки SDK по используемым API в docs/reference/sdk-headers/ (не в гите).
# Заголовки — первоисточник: в них подписи функций и комментарии Apple для установленной версии SDK.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HOST="${RASKLADKA_MAC:-mac-mini}"
DEST="$ROOT/docs/reference/sdk-headers"
SDK=/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk/System/Library/Frameworks
FILES=(
  CoreGraphics.framework/Headers/CGEvent.h
  CoreGraphics.framework/Headers/CGEventTypes.h
  CoreGraphics.framework/Headers/CGEventSource.h
  CoreGraphics.framework/Headers/CGRemoteOperation.h
  Carbon.framework/Frameworks/HIToolbox.framework/Headers/TextInputSources.h
  Carbon.framework/Frameworks/HIToolbox.framework/Headers/Events.h
  Carbon.framework/Frameworks/HIToolbox.framework/Headers/CarbonEventsCore.h
  CoreServices.framework/Frameworks/CarbonCore.framework/Headers/UnicodeUtilities.h
  ApplicationServices.framework/Frameworks/HIServices.framework/Headers/AXUIElement.h
  ApplicationServices.framework/Frameworks/HIServices.framework/Headers/AXAttributeConstants.h
  ApplicationServices.framework/Frameworks/HIServices.framework/Headers/AXError.h
  ApplicationServices.framework/Frameworks/HIServices.framework/Headers/AXValue.h
  AppKit.framework/Headers/NSPasteboard.h
  AppKit.framework/Headers/NSStatusItem.h
  AppKit.framework/Headers/NSEvent.h
  IOKit.framework/Headers/hid/IOHIDUsageTables.h
  IOKit.framework/Headers/hidsystem/IOHIDLib.h
  IOKit.framework/Headers/hidsystem/IOLLEvent.h
  ServiceManagement.framework/Headers/SMAppService.h
)
mkdir -p "$DEST"
ssh "$HOST" "cd $SDK && tar cf - ${FILES[*]}" | tar xf - -C "$DEST" 2>/dev/null
find "$DEST" -name '*.h' | wc -l
