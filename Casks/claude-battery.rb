cask "claude-battery" do
  version "0.9.5"
  sha256 "0325f6468c7a6ee0f2531c9f4affb2080d3cb4a76a3f0b694de2e29c6f56a781"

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
