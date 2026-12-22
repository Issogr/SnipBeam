import AppKit
import QuartzCore

// A separate process supplies repeatable animated content; SnipBeam excludes its own windows.
@main
final class PerformanceFixture: NSObject, NSApplicationDelegate {
    private var windows: [NSWindow] = []

    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = PerformanceFixture()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }

    @MainActor func applicationDidFinishLaunching(_ notification: Notification) {
        let backdrop = CommandLine.arguments.contains("--backdrop")
        windows = NSScreen.screens.map { screen in
            let frame = CGRect(x: screen.frame.minX + 80, y: screen.frame.minY + 80,
                               width: min(640, screen.frame.width - 80) * 0.9, height: min(360, screen.frame.height - 80))
            let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.title = "SnipBeam performance fixture"
            window.level = backdrop ? NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue - 1) : .floating
            let view = NSView(frame: CGRect(origin: .zero, size: frame.size))
            view.wantsLayer = true
            let animation = CABasicAnimation(keyPath: "backgroundColor")
            animation.fromValue = NSColor.systemBlue.cgColor
            animation.toValue = NSColor.systemGreen.cgColor
            animation.duration = 1
            animation.autoreverses = true
            animation.repeatCount = .infinity
            view.layer?.add(animation, forKey: "color")
            let magenta = NSColor(srgbRed: 1, green: 0, blue: 1, alpha: 1)
            let yellow = NSColor(srgbRed: 1, green: 1, blue: 0, alpha: 1)
            for (x, color) in [(0.1, backdrop ? yellow : magenta), (0.6, backdrop ? magenta : yellow)] {
                let marker = CALayer()
                marker.frame = CGRect(x: frame.width * x, y: frame.height * 0.25,
                                      width: frame.width * 0.3, height: frame.height * 0.5)
                marker.backgroundColor = color.cgColor
                view.layer?.addSublayer(marker)
            }
            window.contentView = view
            window.orderFrontRegardless()
            return window
        }
    }
}
