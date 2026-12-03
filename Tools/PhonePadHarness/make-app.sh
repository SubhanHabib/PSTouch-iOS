#!/bin/zsh
# Wraps the harness in a Mac app, so it can use Bluetooth (the system needs
# NSBluetoothAlwaysUsageDescription in the app's Info.plist) and asks for
# Bluetooth and Local Network itself.
#
#   Tools/PhonePadHarness/make-app.sh OUT_DIR [signing identity]
#   open -n -W --stdout log --stderr log [--env PHONEPAD_DUMP=1] OUT_DIR/PhonePadHarness.app --args receive 60 "PhonePad Mac"
set -e
cd "${0:A:h}/../.."
out=${1:?output directory}
app=$out/PhonePadHarness.app
rm -rf $app && mkdir -p $app/Contents/MacOS
xcrun swiftc -O -parse-as-library Tools/PhonePadHarness/main.swift Sources/RecompGamepadUI/PhonePadLink.swift -o $app/Contents/MacOS/phonepad
cat > $app/Contents/Info.plist <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleIdentifier</key><string>org.nfsrecomp.phonepad-harness</string>
	<key>CFBundleName</key><string>PhonePad Harness</string>
	<key>CFBundleExecutable</key><string>phonepad</string>
	<key>CFBundlePackageType</key><string>APPL</string>
	<key>CFBundleShortVersionString</key><string>1.0</string>
	<key>CFBundleVersion</key><string>1</string>
	<key>LSUIElement</key><true/>
	<key>NSBluetoothAlwaysUsageDescription</key><string>Measures an iPhone controller over Bluetooth.</string>
	<key>NSLocalNetworkUsageDescription</key><string>Measures an iPhone controller over the local network.</string>
	<key>NSBonjourServices</key><array><string>_nfspad._udp</string></array>
</dict>
</plist>
EOF
codesign --force --sign "${2:--}" $app
# Without a LaunchServices record macOS never asks for Local Network, and blocks it.
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f $app
echo $app
