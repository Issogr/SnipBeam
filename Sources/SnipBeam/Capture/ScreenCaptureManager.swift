import AppKit
import CoreMedia
import ScreenCaptureKit

@MainActor
final class ScreenCaptureManager: NSObject, SCStreamDelegate {
    // The Dock process also owns the Command-Tab app switcher.
    static let dockBundleID = "com.apple.dock"
    // SCStreamConfiguration does not retain its background color.
    private static let backgroundColor = CGColor(gray: 0, alpha: 1)

    // Only pointer equality crosses queues. Retaining the object prevents address reuse before the check.
    private struct StreamIdentity: @unchecked Sendable {
        let stream: SCStream
    }

    private var stream: SCStream?
    private var receiver: FrameReceiver?
    private var isRunning = false
    private var includedProcesses: [pid_t: String] = [:]
    var onError: ((Error) -> Void)?

    static func content() async throws -> SCShareableContent {
        try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
    }

    func start(region: CaptureRegion,
                renderer: FrameRenderer, showsCursor: Bool, hiddenAppBundleIDs: Set<String>) async throws {
        guard stream == nil else { throw CaptureError.message("Capture is already running. Close the preview and retry.") }
        let content = try await Self.content()
        try Task.checkCancellation()
        let filter = try contentFilter(region: region, content: content, hiding: hiddenAppBundleIDs)
        let receiver = FrameReceiver(renderer: renderer)
        let stream = try SCStream(filter: filter, configuration: configuration(region, showsCursor: showsCursor), delegate: self)
        try stream.addStreamOutput(receiver, type: .screen, sampleHandlerQueue: renderer.queue)
        self.receiver = receiver
        self.stream = stream
        do {
            try await startStream()
        } catch {
            receiver.setEnabled(false)
            self.stream = nil
            self.receiver = nil
            throw error
        }
    }

    func stop() async throws {
        includedProcesses.removeAll()
        guard let stream else { return }
        self.stream = nil
        receiver?.setEnabled(false)
        defer {
            if let receiver { try? stream.removeStreamOutput(receiver, type: .screen) }
            receiver = nil
            isRunning = false
        }
        if isRunning { try await stream.stopCapture() }
    }

    func pause() async throws {
        guard let stream, isRunning else { return }
        receiver?.setEnabled(false)
        try await stream.stopCapture()
        isRunning = false
        await receiver?.drain()
    }

    func resume(region: CaptureRegion, hiddenAppBundleIDs: Set<String>) async throws {
        try validate(region)
        guard stream != nil, !isRunning else {
            throw CaptureError.message("The paused stream is no longer available. Select Region again.")
        }
        let content = try await Self.content()
        try Task.checkCancellation()
        try await install(contentFilter(region: region, content: content, hiding: hiddenAppBundleIDs))
        try await startStream()
    }

    private func startStream() async throws {
        try Task.checkCancellation()
        guard let stream else { throw CaptureError.message("Capture has stopped. Select Region again.") }
        receiver?.setEnabled(true)
        do {
            try await stream.startCapture()
            guard self.stream === stream else {
                throw CaptureError.message("The capture stream stopped while resuming. Select Region again.")
            }
            isRunning = true
        } catch {
            receiver?.setEnabled(false)
            throw error
        }
    }

    func updateCursor(_ showsCursor: Bool, region: CaptureRegion) async throws {
        guard let stream else { throw CaptureError.message("Capture has stopped. Select Region again.") }
        try await stream.updateConfiguration(configuration(region, showsCursor: showsCursor))
    }

    func install(_ filter: SCContentFilter) async throws {
        guard let stream else { throw CaptureError.message("Capture has stopped. Select Region again.") }
        try await stream.updateContentFilter(filter)
    }

    func suspendFrameDelivery() {
        receiver?.setEnabled(false)
    }

    private func allowedApps(_ content: SCShareableContent, hiding: Set<String>) -> [SCRunningApplication] {
        content.applications.filter {
            $0.processID > 0 && $0.processID != ProcessInfo.processInfo.processIdentifier &&
            !$0.bundleIdentifier.isEmpty && $0.bundleIdentifier != Bundle.main.bundleIdentifier &&
            $0.bundleIdentifier != Self.dockBundleID && !hiding.contains($0.bundleIdentifier)
        }
    }

    func changedFilter(region: CaptureRegion, content: SCShareableContent, hiding: Set<String>) throws -> SCContentFilter? {
        let apps = allowedApps(content, hiding: hiding)
        if apps.count == includedProcesses.count,
           apps.allSatisfy({ includedProcesses[$0.processID] == $0.bundleIdentifier }) { return nil }
        return try contentFilter(region: region, content: content, apps: apps)
    }

    func contentFilter(region: CaptureRegion, content: SCShareableContent, hiding: Set<String>) throws -> SCContentFilter {
        try contentFilter(region: region, content: content, apps: allowedApps(content, hiding: hiding))
    }

    private func contentFilter(region: CaptureRegion, content: SCShareableContent,
                               apps: [SCRunningApplication]) throws -> SCContentFilter {
        try validate(region)
        guard !apps.isEmpty else {
            throw CaptureError.message("No identified apps are available to share. Open or unhide an app and select the region again.")
        }
        guard let display = content.displays.first(where: { $0.displayID == region.display.displayID }),
              display.frame == region.display.frame else {
            throw CaptureError.message("The selected display or region is no longer available. Select Region again.")
        }
        // New processes cannot contribute even one frame before their identity is checked.
        let filter = SCContentFilter(display: display, including: apps, exceptingWindows: [])
        guard CGFloat(filter.pointPixelScale) == region.pixelScale else {
            throw CaptureError.message("The display scale changed. Select Region again.")
        }
        includedProcesses = Dictionary(apps.map { ($0.processID, $0.bundleIdentifier) }, uniquingKeysWith: { first, _ in first })
        return filter
    }

    private func validate(_ region: CaptureRegion) throws {
        guard CGDisplayIsActive(region.display.displayID) != 0,
              CGDisplayBounds(region.display.displayID) == region.display.frame,
              CoordinateConverter.isValidCaptureRect(region.rectInDisplayPoints, displaySize: region.display.frame.size,
                                                       pixelScale: region.pixelScale) else {
            throw CaptureError.message("The selected display or crop is no longer valid. Select Region again.")
        }
    }

    func configuration(_ region: CaptureRegion, showsCursor: Bool) throws -> SCStreamConfiguration {
        try validate(region)
        let config = SCStreamConfiguration()
        config.sourceRect = region.rectInDisplayPoints
        config.width = region.pixelWidth
        config.height = region.pixelHeight
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.colorSpaceName = CGColorSpace.sRGB
        config.backgroundColor = Self.backgroundColor
        config.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        config.queueDepth = 3
        config.showsCursor = showsCursor
        config.capturesAudio = false
        return config
    }

    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        let stopped = StreamIdentity(stream: stream)
        Task { @MainActor [weak self] in
            guard let self, self.stream === stopped.stream else { return }
            self.stream = nil
            self.isRunning = false
            self.receiver?.setEnabled(false)
            self.receiver = nil
            self.onError?(error)
        }
    }
}
