cask "claude-battery" do
  version "0.9.5"
  sha256 "4a70e79a8673c4284db5c026302d21468225f7aca9560bafb874c6203ea1e1fb"

  url "https://github.com/allthingsclaude/battery/releases/download/v0.9.5/Battery-0.9.5.dmg"
  name "Battery"
  desc "Claude Code usage monitor for your menu bar"
  homepage "https://github.com/allthingsclaude/battery"

  app "Battery.app"
  binary "#{appdir}/Battery.app/Contents/Resources/claude-battery"

  zap trash: [
    "~/Library/Preferences/com.allthingsclaude.battery.plist",
    "~/.battery",
  ]
end
