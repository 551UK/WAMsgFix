#!/bin/sh
# Needs clang and ld64.lld 18+, dpkg-deb and an iPhoneOS14.5 SDK (github.com/theos/sdks).
set -eu
cd "$(dirname "$0")"
: "${SDK:?set SDK to the path of iPhoneOS14.5.sdk}"
for f in Tweak Version Settings Status; do
  clang -target arm64-apple-ios12.0 -isysroot "$SDK" -fobjc-arc -fblocks -Os -Wall -Wextra -Wno-unused-parameter -Wno-unused-function -Werror -c src/$f.m -o $f.o
done
ld64.lld-18 -arch arm64 -platform_version ios 12.0 14.5 -syslibroot "$SDK" -dylib -no_fixup_chains -adhoc_codesign \
  -install_name @rpath/WAMsgFix.dylib -lobjc -lSystem -framework Foundation -framework CoreFoundation Tweak.o Version.o Settings.o Status.o -o WAMsgFix.dylib
python3 finish.py WAMsgFix.dylib
for v in rootful rootless; do
  case $v in rootful) a=iphoneos-arm; p= ; fw="firmware (>= 12.0)" ;; rootless) a=iphoneos-arm64; p=/var/jb ; fw="firmware (>= 15.0)" ;; esac
  d=$(mktemp -d); chmod 755 "$d"; t="$d$p/Library/MobileSubstrate/DynamicLibraries"
  mkdir -p "$t" "$d/DEBIAN"
  install -m755 WAMsgFix.dylib "$t/"
  mkdir -p "$d$p/Library/PreferenceLoader/Preferences"
  install -m644 layout/* "$d$p/Library/PreferenceLoader/Preferences/"
  echo '{ Filter = { Bundles = ( "net.whatsapp.WhatsApp", "net.whatsapp.WhatsApp.ServiceExtension", "net.whatsapp.WhatsApp.NotificationExtension", "net.whatsapp.WhatsApp.Intents", "net.whatsapp.WhatsApp.ShareExtension", "net.whatsapp.WhatsApp.WidgetExtension", "net.whatsapp.WhatsApp.BroadcastUploadExtension", "net.whatsapp.WhatsAppSMB", "net.whatsapp.WhatsAppSMB.ServiceExtension", "net.whatsapp.WhatsAppSMB.NotificationExtension", "net.whatsapp.WhatsAppSMB.Intents", "net.whatsapp.WhatsAppSMB.ShareExtension", "net.whatsapp.WhatsAppSMB.WidgetExtension", "net.whatsapp.WhatsAppSMB.BroadcastUploadExtension" ); }; }' > "$t/WAMsgFix.plist"
  cat > "$d/DEBIAN/control" <<END
Package: uk.551.wamsgfix
Name: WAMsgFix
Version: 1.1.0
Architecture: $a
Maintainer: 551.UK
Section: Tweaks
Depends: mobilesubstrate, preferenceloader, $fw
Conflicts: uk.551.watextcompat, uk.551.wareporttoken, uk.551.watokenfix, com.mhsternice.wasendfix
Replaces: com.mhsternice.wasendfix
Description: Fixes one tick, grey clock and notifications on old WhatsApp versions
 Messages stuck on one tick now get delivered.
 .
 Messages stuck on the grey clock now send.
 .
 Push notifications come through when WhatsApp is closed.
 .
 Works with WhatsApp and WhatsApp Business. Replaces WASendFix. You can change the WhatsApp and iOS version it reports in Settings.
END
  install -m755 postinst "$d/DEBIAN/postinst"
  dpkg-deb -Zxz --root-owner-group --build "$d" "WAMsgFix_1.1.0_$v.deb" >/dev/null
  rm -rf "$d"
done
