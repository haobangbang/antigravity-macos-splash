#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="AntigravitySplashDaemon"
APP_BUNDLE="$PROJECT_DIR/build/${APP_NAME}.app"
INSTALL_DIR="$HOME/Applications"
INSTALLED_APP="$INSTALL_DIR/${APP_NAME}.app"
PLIST_LABEL="com.local.antigravity-splash"
PLIST_PATH="$HOME/Library/LaunchAgents/${PLIST_LABEL}.plist"
LOG_DIR="$HOME/Library/Logs/AntigravitySplash"
SPLASH_DIR="$PROJECT_DIR/splash"
HTML_SRC="$SPLASH_DIR/google_antigravity.html"
CONFIG_DIR="$HOME/.config/antigravity-splash"
CONFIG_HTML="$CONFIG_DIR/splash.html"
UID_NUM="$(id -u)"

cmd="${1:-install}"

uninstall_agent() {
  launchctl bootout "gui/${UID_NUM}/${PLIST_LABEL}" 2>/dev/null || true
  rm -f "$PLIST_PATH"
  pkill -f "${APP_NAME}.app/Contents/MacOS/${APP_NAME}" 2>/dev/null || true
}

sync_runtime_assets() {
  mkdir -p "$CONFIG_DIR"
  if [[ -f "$APP_BUNDLE/Contents/Resources/google_antigravity.html" ]]; then
    cp "$APP_BUNDLE/Contents/Resources/google_antigravity.html" "$CONFIG_HTML"
  elif [[ -f "$HTML_SRC" ]]; then
    cp "$HTML_SRC" "$CONFIG_HTML"
  fi
  for f in model-sync.mjs periodic-data.js detected-models.js; do
    if [[ -f "$SPLASH_DIR/$f" ]]; then
      cp "$SPLASH_DIR/$f" "$CONFIG_DIR/$f"
      xattr -c "$CONFIG_DIR/$f" 2>/dev/null || true
    fi
  done
  xattr -c "$CONFIG_HTML" 2>/dev/null || true
}

if [[ "$cmd" == "uninstall" ]]; then
  uninstall_agent
  rm -rf "$INSTALLED_APP"
  echo "Uninstalled ${PLIST_LABEL} and removed ${INSTALLED_APP}."
  echo "Optional: remove config directory with: rm -rf ~/.config/antigravity-splash"
  exit 0
fi

if [[ "$cmd" == "stop" ]]; then
  launchctl bootout "gui/${UID_NUM}/${PLIST_LABEL}" 2>/dev/null || true
  pkill -f "${APP_NAME}.app/Contents/MacOS/${APP_NAME}" 2>/dev/null || true
  echo "Stopped ${PLIST_LABEL}."
  exit 0
fi

if [[ "$cmd" != "install-prebuilt" ]]; then
  echo "==> Building ${APP_NAME}.app..."
  rm -rf "$APP_BUNDLE"
  mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources" "$LOG_DIR" "$INSTALL_DIR"

  swiftc \
    -O \
    -swift-version 5 \
    -framework Cocoa \
    -framework WebKit \
    -framework QuartzCore \
    "$PROJECT_DIR/Sources/main.swift" \
    -o "$APP_BUNDLE/Contents/MacOS/${APP_NAME}"

  if [[ -f "$HTML_SRC" ]]; then
    cp "$HTML_SRC" "$APP_BUNDLE/Contents/Resources/google_antigravity.html"
    xattr -c "$APP_BUNDLE/Contents/Resources/google_antigravity.html" 2>/dev/null || true
  fi

  cat > "$APP_BUNDLE/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key>
  <string>${APP_NAME}</string>
  <key>CFBundleIdentifier</key>
  <string>${PLIST_LABEL}</string>
  <key>CFBundleName</key>
  <string>${APP_NAME}</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>1.0.0</string>
  <key>LSMinimumSystemVersion</key>
  <string>13.0</string>
  <key>LSUIElement</key>
  <true/>
  <key>NSHighResolutionCapable</key>
  <true/>
</dict>
</plist>
EOF

  codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true

  if [[ "$cmd" == "build" ]]; then
    echo "Built at: $APP_BUNDLE"
    exit 0
  fi

  if [[ "$cmd" == "test" ]]; then
    sync_runtime_assets
    echo "==> Launching live preview (--test)..."
    "$APP_BUNDLE/Contents/MacOS/${APP_NAME}" --test
    exit 0
  fi
fi

mkdir -p "$LOG_DIR" "$INSTALL_DIR" "$CONFIG_DIR"
sync_runtime_assets

echo "==> Installing to $INSTALLED_APP..."
uninstall_agent
rm -rf "$INSTALLED_APP"
cp -R "$APP_BUNDLE" "$INSTALLED_APP"
codesign --force --deep --sign - "$INSTALLED_APP" >/dev/null 2>&1 || true

mkdir -p "$HOME/Library/LaunchAgents"
cat > "$PLIST_PATH" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>${PLIST_LABEL}</string>
  <key>ProgramArguments</key>
  <array>
    <string>${INSTALLED_APP}/Contents/MacOS/${APP_NAME}</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <true/>
  <key>StandardOutPath</key>
  <string>${LOG_DIR}/stdout.log</string>
  <key>StandardErrorPath</key>
  <string>${LOG_DIR}/stderr.log</string>
</dict>
</plist>
EOF

launchctl bootstrap "gui/${UID_NUM}" "$PLIST_PATH"
sleep 0.5
launchctl print "gui/${UID_NUM}/${PLIST_LABEL}" | grep -E "state =|pid =" || true
echo "==> Installed and running! Config: ~/.config/antigravity-splash/config.json"
