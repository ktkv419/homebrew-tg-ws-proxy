cask "tg-ws-proxy" do
  version "1.11.4"
  sha256 "80dd659767589e5895314d1d0279799b5864c3a02bcbee1aa6a46232f366db95"

  url "https://github.com/Flowseal/tg-ws-proxy/releases/download/v#{version}/TgWsProxy_macos_universal.dmg"
  name "TG WS Proxy"
  desc "Telegram Desktop WebSocket bridge proxy with menu bar UI"
  homepage "https://github.com/Flowseal/tg-ws-proxy"

  depends_on :macos

  app "TG WS Proxy.app"

  uninstall quit: "com.tgwsproxy.app"

  zap trash: [
    "~/Library/Application Support/TgWsProxy",
    "~/Library/Caches/com.tgwsproxy.app",
    "~/Library/Preferences/com.tgwsproxy.app.plist",
    "~/Library/Saved Application State/com.tgwsproxy.app.savedState",
  ]

  caveats <<~EOS
    TG WS Proxy is a menu bar app: it has no Dock icon. After launching it,
    look for its icon in the menu bar. The local proxy listens on
    127.0.0.1:1443 by default.

    This build is ad-hoc signed and not notarized by Apple. If macOS blocks
    the first launch, open System Settings -> Privacy & Security and choose
    "Open Anyway", or run:
      xattr -dr com.apple.quarantine "/Applications/TG WS Proxy.app"
  EOS
end
