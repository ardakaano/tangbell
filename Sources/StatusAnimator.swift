import AppKit

final class StatusAnimator {
    enum Mode: Equatable {
        case idle
        case busy
        case waiting
    }

    private enum Overlay {
        case none
        case celebrate
        case shake
    }

    private weak var button: NSStatusBarButton?
    private var tickTimer: Timer?
    private var scheduled: DispatchWorkItem?
    private var mode: Mode = .idle
    private var symbol = "bell.fill"
    private var enabled = true
    private var overlay: Overlay = .none
    private var overlayStart = Date()
    private var overlayDuration: TimeInterval = 0
    private var burstStart = Date()
    private var burstDuration: TimeInterval = 0
    private var burstActive = false
    private var cache: [String: NSImage] = [:]
    private var attached = false

    init() {
        NotificationCenter.default.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.applyCurrentState()
        }
    }

    deinit {
        tickTimer?.invalidate()
        scheduled?.cancel()
    }

    func attach(_ button: NSStatusBarButton) {
        guard self.button !== button else { return }
        self.button = button
        button.imageScaling = .scaleProportionallyDown
        attached = true
        applyCurrentState()
    }

    func setEnabled(_ enabled: Bool) {
        guard self.enabled != enabled else { return }
        self.enabled = enabled
        if !enabled { cancelAll() }
        applyCurrentState()
    }

    func update(symbol: String, mode: Mode) {
        let changed = self.symbol != symbol || self.mode != mode
        self.symbol = symbol
        self.mode = mode

        if changed {
            scheduled?.cancel()
            scheduled = nil
            if overlay == .none {
                if mode == .idle {
                    cancelAll()
                    renderStatic()
                    return
                }
                if enabled, !reduceMotion, attached {
                    startBurst(0.65)
                }
            }
        }
        applyCurrentState()
    }

    func celebrate() {
        guard enabled, !reduceMotion, attached else { return }
        overlay = .celebrate
        overlayStart = Date()
        overlayDuration = 1.5
        startBurst(overlayDuration)
    }

    func shake() {
        guard enabled, !reduceMotion, attached else { return }
        overlay = .shake
        overlayStart = Date()
        overlayDuration = 0.7
        startBurst(overlayDuration)
    }

    private var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private func applyCurrentState() {
        guard attached else { return }
        if !enabled || reduceMotion {
            cancelAll()
            renderStatic()
            return
        }
        if overlay != .none {
            if !burstActive { startBurst(overlayDuration) }
            return
        }
        if mode == .idle {
            cancelAll()
            renderStatic()
            return
        }
        if !burstActive && scheduled == nil {
            startBurst(0.65)
        }
    }

    private func startBurst(_ duration: TimeInterval) {
        guard attached, enabled, !reduceMotion else { return }
        scheduled?.cancel()
        scheduled = nil
        burstStart = Date()
        burstDuration = max(0.2, duration)
        burstActive = true
        startTickTimer()
        render(at: Date())
    }

    private func startTickTimer() {
        guard tickTimer == nil else { return }
        let timer = Timer(timeInterval: 0.09, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(timer, forMode: .common)
        tickTimer = timer
    }

    private func stopTickTimer() {
        tickTimer?.invalidate()
        tickTimer = nil
    }

    private func cancelAll() {
        scheduled?.cancel()
        scheduled = nil
        stopTickTimer()
        burstActive = false
    }

    private func scheduleNextBurst(after delay: TimeInterval) {
        guard enabled, !reduceMotion, attached, overlay == .none, mode != .idle else { return }
        scheduled?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.scheduled = nil
            guard self.enabled, !self.reduceMotion, self.overlay == .none, self.mode != .idle else { return }
            self.startBurst(0.65)
        }
        scheduled = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func tick() {
        guard attached else { return }
        let now = Date()

        if overlay != .none, now.timeIntervalSince(overlayStart) >= overlayDuration {
            overlay = .none
        }

        if burstActive, now.timeIntervalSince(burstStart) >= burstDuration {
            burstActive = false
            stopTickTimer()
            renderStatic()
            if overlay == .none {
                if mode == .waiting {
                    scheduleNextBurst(after: 1.35)
                } else if mode == .busy {
                    scheduleNextBurst(after: 2.7)
                }
            }
            return
        }

        if !enabled || reduceMotion {
            cancelAll()
            renderStatic()
            return
        }
        render(at: now)
    }

    private func renderStatic() {
        button?.image = image(for: symbol, angle: 0, scale: 1)
    }

    private func render(at now: Date) {
        var angle: CGFloat = 0
        var scale: CGFloat = 1

        switch overlay {
        case .celebrate:
            let progress = min(1, max(0, now.timeIntervalSince(overlayStart) / overlayDuration))
            angle = 15 * sin(progress * 8 * .pi) * (1 - progress)
            scale = 1 + 0.06 * sin(progress * .pi)
        case .shake:
            let progress = min(1, max(0, now.timeIntervalSince(overlayStart) / overlayDuration))
            angle = 7 * sin(now.timeIntervalSince(overlayStart) * 42) * (1 - progress)
        case .none:
            let progress = min(1, max(0, now.timeIntervalSince(burstStart) / burstDuration))
            switch mode {
            case .busy:
                angle = 5 * sin(progress * 2 * .pi)
                scale = 1 + 0.03 * sin(progress * 2 * .pi + .pi / 2)
            case .waiting:
                angle = 11 * sin(progress * 3 * .pi)
                scale = 1 + 0.025 * sin(progress * 2 * .pi)
            case .idle:
                break
            }
        }

        button?.image = image(for: symbol, angle: angle, scale: scale)
    }

    private func image(for symbol: String, angle: CGFloat, scale: CGFloat) -> NSImage {
        let roundedAngle = (angle * 2).rounded() / 2
        let roundedScale = (scale * 100).rounded() / 100
        let key = "\(symbol)|\(roundedAngle)|\(roundedScale)"
        if let cached = cache[key] { return cached }

        let canvas: CGFloat = 20
        let configuration = NSImage.SymbolConfiguration(pointSize: 14.5, weight: .medium)
        let base = NSImage(systemSymbolName: symbol, accessibilityDescription: "Mandalina Zili")?
            .withSymbolConfiguration(configuration)

        let rendered = NSImage(size: NSSize(width: canvas, height: canvas), flipped: false) { _ in
            guard let base, let context = NSGraphicsContext.current else { return false }
            context.cgContext.translateBy(x: canvas / 2, y: canvas / 2)
            context.cgContext.rotate(by: angle * .pi / 180)
            context.cgContext.scaleBy(x: scale, y: scale)
            let size = base.size
            base.draw(in: NSRect(
                x: -size.width / 2,
                y: -size.height / 2,
                width: size.width,
                height: size.height
            ))
            return true
        }
        rendered.isTemplate = true
        cache[key] = rendered
        if cache.count > 96 { cache.removeAll(keepingCapacity: true) }
        return rendered
    }
}
