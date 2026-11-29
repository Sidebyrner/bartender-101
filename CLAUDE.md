# bartender-101-sellable

## Build & visual QA

- Use MobileBuildMCP tools instead of raw xcodebuild/xcrun/simctl. Project and scheme defaults are in `.mobilebuildmcp/config.yaml`.
- After any UI change: build and run in the simulator, then screenshot (and `snapshot_ui`) every affected screen. Check spacing, alignment, type, color, Dark Mode and Dynamic Type before calling it done.
- For single-view tweaks, use the Xcode MCP's SwiftUI preview rendering (needs Xcode open) instead of a full build.
- Check Apple's Human Interface Guidelines and current SwiftUI docs through Sosumi (e.g. `design/human-interface-guidelines/...`) instead of relying on memory, especially for Liquid Glass and iOS 26 / macOS 26 styling.
