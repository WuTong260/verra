import SwiftUI
import UIKit
import VerraCore
import WebRTC

/// Bridges `FullscreenCanvasController` into SwiftUI while keeping UIKit's
/// status-bar hiding, Home indicator deferral, 240 Hz Apple Pencil Pro sampling,
/// and soft-keyboard Chinese IME control.
struct FullscreenCanvasRepresentable: UIViewControllerRepresentable {
    let controller: SessionController
    let videoTrack: RTCVideoTrack?
    let touchMode: TouchMode
    @Binding var keyboardActive: Bool
    let onPencilSqueeze: () -> Void

    func makeUIViewController(context: Context) -> FullscreenCanvasController {
        let vc = FullscreenCanvasController(session: controller, onPencilSqueeze: onPencilSqueeze)
        return vc
    }

    func updateUIViewController(_ vc: FullscreenCanvasController, context: Context) {
        vc.apply(
            track: videoTrack,
            touchMode: touchMode,
            keyboardActive: keyboardActive
        )
    }
}

/// True edge-to-edge UIKit container (`prefersStatusBarHidden = true`,
/// `prefersHomeIndicatorAutoHidden = true`, `preferredScreenEdgesDeferringSystemGestures = .all`)
/// rendering WebRTC Metal video frames and capturing Apple Pencil Pro, multi-touch,
/// soft keyboard IME, and hardware keyboard events.
final class FullscreenCanvasController: UIViewController {
    private let session: SessionController
    private let onPencilSqueeze: () -> Void

    private let videoView = RTCMTLVideoView(frame: .zero)
    private let cursorLayer = CALayer()
    private let imeProxy = IMEProxyTextField(frame: .zero)

    private weak var boundTrack: RTCVideoTrack?
    private var videoResolution: CGSize = .zero
    private var touchMode: TouchMode = .direct
    private var activePencilTouch: UITouch?
    private var activeDirectTouch: UITouch?
    private var activeTrackpadTouch: UITouch?
    private var lastTrackpadPoint: CGPoint = .zero
    private var trackpadMoved = false
    private var lastTwoFingerPoint: CGPoint?
    private var twoFingerMoved = false
    private var activeTouchesCount = 0
    private var longPressTimer: Timer?
    private var longPressTriggered = false
    private var keyboardRequested = false

    init(session: SessionController, onPencilSqueeze: @escaping () -> Void) {
        self.session = session
        self.onPencilSqueeze = onPencilSqueeze
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - True Fullscreen System Chrome Overrides

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { .all }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        view.isMultipleTouchEnabled = true
        view.insetsLayoutMarginsFromSafeArea = false

        videoView.delegate = self
        videoView.isEnabled = true
        videoView.videoContentMode = .scaleAspectFit
        videoView.backgroundColor = .black
        videoView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(videoView)

        NSLayoutConstraint.activate([
            videoView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            videoView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            videoView.topAnchor.constraint(equalTo: view.topAnchor),
            videoView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        session.onVideoTrackUpdated = { [weak self] track in
            self?.bindTrack(track)
        }
        session.onCursorUpdated = { [weak self] pos, images in
            self?.updateCursorLayer(pos: pos, images: images)
        }
        session.onLayoutUpdated = { [weak self] activeStream in
            self?.applyActiveStreamLayout(activeStream)
        }
        if let existingTrack = session.videoTrack {
            bindTrack(existingTrack)
        }
        if let currentStream = session.streams.first {
            applyActiveStreamLayout(currentStream)
        }

        // Hardware cursor overlay layer
        cursorLayer.isHidden = true
        cursorLayer.zPosition = 50
        view.layer.addSublayer(cursorLayer)

        // Hidden IME input proxy for iPadOS soft keyboard (Pinyin / Handwriting / Dictation)
        imeProxy.alpha = 0.01
        imeProxy.frame = CGRect(x: 0, y: 0, width: 1, height: 1)
        imeProxy.onCommitText = { [weak self] text in
            self?.session.sendText(text)
        }
        imeProxy.onDeleteBackward = { [weak self] in
            self?.session.sendInputs([
                .keyDown(keycode: MacKeycode.delete),
                .keyUp(keycode: MacKeycode.delete),
            ])
        }
        imeProxy.onReturnKey = { [weak self] in
            self?.session.sendInputs([
                .keyDown(keycode: MacKeycode.returnKey),
                .keyUp(keycode: MacKeycode.returnKey),
            ])
        }
        view.addSubview(imeProxy)

        // Apple Pencil Pro / Pencil hover gesture (hover preview + tilt + barrel roll)
        let hover = UIHoverGestureRecognizer(target: self, action: #selector(handleHover(_:)))
        hover.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.pencil.rawValue)]
        view.addGestureRecognizer(hover)

        // Apple Pencil Pro squeeze & double-tap interaction
        let pencilInteraction = UIPencilInteraction()
        pencilInteraction.delegate = self
        view.addInteraction(pencilInteraction)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        setNeedsStatusBarAppearanceUpdate()
        setNeedsUpdateOfHomeIndicatorAutoHidden()
        setNeedsUpdateOfScreenEdgesDeferringSystemGestures()
        notifyCanvasSize()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        notifyCanvasSize()
    }

    func apply(
        track: RTCVideoTrack?,
        touchMode: TouchMode,
        keyboardActive: Bool
    ) {
        self.touchMode = touchMode
        bindTrack(track)

        if keyboardActive != keyboardRequested {
            keyboardRequested = keyboardActive
            if keyboardActive {
                imeProxy.becomeFirstResponder()
            } else {
                imeProxy.resignFirstResponder()
            }
        }
    }

    private func bindTrack(_ track: RTCVideoTrack?) {
        guard boundTrack !== track else { return }
        boundTrack?.remove(videoView)
        boundTrack = track
        if let track {
            track.isEnabled = true
            videoView.isEnabled = true
            track.add(videoView)
        }
    }

    private func notifyCanvasSize() {
        let size = view.bounds.size
        guard size.width > 0, size.height > 0 else { return }
        let scale = view.window?.screen.scale ?? UIScreen.main.scale
        session.updateCanvasSize(pointsSize: size, scale: scale)
    }

    private func applyActiveStreamLayout(_ stream: DisplayInfo?) {
        if let stream, stream.width > 0, stream.height > 0 {
            videoResolution = CGSize(width: stream.width, height: stream.height)
        }
        updateCursorLayer(pos: session.cursorPos, images: session.cursorImages)
    }

    private func currentVideoRect() -> CGRect {
        let bounds = view.bounds
        guard videoResolution.width > 0, videoResolution.height > 0 else { return bounds }
        let r = DisplayGeometry.aspectFitRect(
            contentWidth: videoResolution.width,
            contentHeight: videoResolution.height,
            containerWidth: bounds.width,
            containerHeight: bounds.height
        )
        return CGRect(x: r.x, y: r.y, width: r.width, height: r.height)
    }

    private func normalizedLocation(of point: CGPoint) -> (x: Float, y: Float)? {
        let rect = currentVideoRect()
        return DisplayGeometry.normalizePoint(
            x: point.x,
            y: point.y,
            videoRectX: rect.minX,
            videoRectY: rect.minY,
            videoRectWidth: rect.width,
            videoRectHeight: rect.height
        )
    }

    private func updateCursorLayer(
        pos: CursorPos?,
        images: [UInt32: (image: UIImage, hx: CGFloat, hy: CGFloat, scale: CGFloat)]
    ) {
        guard let pos, pos.isVisible, !pos.isBaked, pos.stream != WireConstants.cursorOffStream else {
            cursorLayer.isHidden = true
            return
        }
        let rect = currentVideoRect()
        let cx = rect.minX + CGFloat(pos.x) * rect.width
        let cy = rect.minY + CGFloat(pos.y) * rect.height

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let entry = images[pos.shape] {
            let w = entry.image.size.width / entry.scale
            let h = entry.image.size.height / entry.scale
            cursorLayer.contents = entry.image.cgImage
            cursorLayer.bounds = CGRect(x: 0, y: 0, width: w, height: h)
            cursorLayer.anchorPoint = CGPoint(
                x: entry.hx / max(1, entry.image.size.width),
                y: entry.hy / max(1, entry.image.size.height)
            )
            cursorLayer.position = CGPoint(x: cx, y: cy)
            cursorLayer.backgroundColor = nil
            cursorLayer.cornerRadius = 0
            cursorLayer.isHidden = false
        } else {
            cursorLayer.contents = nil
            cursorLayer.bounds = CGRect(x: 0, y: 0, width: 10, height: 10)
            cursorLayer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            cursorLayer.position = CGPoint(x: cx, y: cy)
            cursorLayer.backgroundColor = UIColor.white.withAlphaComponent(0.9).cgColor
            cursorLayer.cornerRadius = 5
            cursorLayer.isHidden = false
        }
        CATransaction.commit()
    }

    // MARK: - Apple Pencil Pro Hover

    @objc private func handleHover(_ gesture: UIHoverGestureRecognizer) {
        switch gesture.state {
        case .began, .changed:
            let point = gesture.location(in: view)
            guard let norm = normalizedLocation(of: point) else { return }
            let vec = gesture.azimuthUnitVector(in: view)
            let tilt = PencilMath.tiltDegrees(
                altitudeRadians: gesture.altitudeAngle,
                azimuthDX: vec.dx,
                azimuthDY: vec.dy
            )
            var twist: Float = 0
            if #available(iOS 17.5, *) {
                twist = PencilMath.barrelRollDegrees(rollAngleRadians: gesture.rollAngle)
            }
            session.sendInputs([
                .pen(near: true, pressure: 0, tiltX: tilt.tiltX, tiltY: tilt.tiltY, twist: twist),
                .mouseMove(x: norm.x, y: norm.y, stream: 0),
            ])
        case .ended, .cancelled:
            if activePencilTouch == nil {
                session.sendInput(.pen(near: false, pressure: 0, tiltX: 0, tiltY: 0, twist: 0))
            }
        default:
            break
        }
    }

    // MARK: - Apple Pencil Pro + Multi-Touch Handling

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        activeTouchesCount = event?.allTouches?.filter { $0.phase != .ended && $0.phase != .cancelled }.count ?? touches.count

        // Priority 1: Apple Pencil Pro direct 240 Hz sampling
        if let pencil = touches.first(where: { $0.type == .pencil }) {
            cancelLongPress()
            activePencilTouch = pencil
            sendPencilSample(pencil, phase: .began, event: event)
            return
        }

        // Two-finger gestures (scroll / right-click tap) in both touch modes
        let fingerTouches = (event?.allTouches ?? touches).filter {
            $0.type != .pencil && $0.phase != .ended && $0.phase != .cancelled
        }
        if fingerTouches.count == 2 {
            cancelLongPress()
            if activeDirectTouch != nil {
                session.sendInput(.mouseUp(button: 0))
                activeDirectTouch = nil
            }
            activeTrackpadTouch = nil
            lastTwoFingerPoint = centroid(of: fingerTouches)
            twoFingerMoved = false
            return
        }

        guard let finger = touches.first(where: { $0.type != .pencil }) else { return }
        switch touchMode {
        case .direct:
            activeDirectTouch = finger
            longPressTriggered = false
            let pt = finger.location(in: view)
            if let norm = normalizedLocation(of: pt) {
                session.sendInputs([
                    .mouseMove(x: norm.x, y: norm.y, stream: 0),
                    .mouseDown(button: 0),
                ])
                scheduleLongPressRightClick(at: norm)
            }
        case .trackpad:
            activeTrackpadTouch = finger
            lastTrackpadPoint = finger.location(in: view)
            trackpadMoved = false
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let pencil = activePencilTouch, touches.contains(pencil) {
            sendPencilSample(pencil, phase: .moved, event: event)
            return
        }

        let fingerTouches = (event?.allTouches ?? touches).filter {
            $0.type != .pencil && $0.phase != .ended && $0.phase != .cancelled
        }
        if fingerTouches.count == 2, let prev = lastTwoFingerPoint {
            let now = centroid(of: fingerTouches)
            let dx = Float(now.x - prev.x)
            let dy = Float(now.y - prev.y)
            if abs(dx) > 1.5 || abs(dy) > 1.5 {
                twoFingerMoved = true
                // Natural scrolling: finger down -> content down (negative wheel dy)
                session.sendInput(.scroll(dx: -dx * 1.4, dy: -dy * 1.4))
                lastTwoFingerPoint = now
            }
            return
        }

        if let direct = activeDirectTouch, touches.contains(direct) {
            let pt = direct.location(in: view)
            let prev = direct.previousLocation(in: view)
            if hypot(pt.x - prev.x, pt.y - prev.y) > 4 {
                cancelLongPress()
            }
            if !longPressTriggered, let norm = normalizedLocation(of: pt) {
                session.sendInput(.mouseMove(x: norm.x, y: norm.y, stream: 0))
            }
        } else if let pad = activeTrackpadTouch, touches.contains(pad) {
            let pt = pad.location(in: view)
            let dx = Float(pt.x - lastTrackpadPoint.x)
            let dy = Float(pt.y - lastTrackpadPoint.y)
            if hypot(dx, dy) > 1.0 {
                trackpadMoved = true
                let speed: Float = 1.6
                session.sendInput(.mouseMoveBy(dx: dx * speed, dy: dy * speed))
                lastTrackpadPoint = pt
            }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        finishTouches(touches, event: event, cancelled: false)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        finishTouches(touches, event: event, cancelled: true)
    }

    private func finishTouches(_ touches: Set<UITouch>, event: UIEvent?, cancelled: Bool) {
        if let pencil = activePencilTouch, touches.contains(pencil) {
            sendPencilSample(pencil, phase: .ended, event: event)
            activePencilTouch = nil
            return
        }

        if lastTwoFingerPoint != nil {
            let remainingFingers = (event?.allTouches ?? []).filter {
                $0.type != .pencil && !touches.contains($0) && $0.phase != .ended && $0.phase != .cancelled
            }
            if remainingFingers.isEmpty {
                if !cancelled && !twoFingerMoved {
                    // Two-finger tap -> right click
                    session.sendInputs([.mouseDown(button: 2), .mouseUp(button: 2)])
                }
                lastTwoFingerPoint = nil
                twoFingerMoved = false
            }
            return
        }

        if let direct = activeDirectTouch, touches.contains(direct) {
            cancelLongPress()
            if !longPressTriggered {
                session.sendInput(.mouseUp(button: 0))
            }
            activeDirectTouch = nil
            longPressTriggered = false
        }

        if let pad = activeTrackpadTouch, touches.contains(pad) {
            if !cancelled && !trackpadMoved {
                session.sendInputs([.mouseDown(button: 0), .mouseUp(button: 0)])
            }
            activeTrackpadTouch = nil
            trackpadMoved = false
        }
    }

    private func sendPencilSample(_ touch: UITouch, phase: UITouch.Phase, event: UIEvent?) {
        let samples = event?.coalescedTouches(for: touch) ?? [touch]
        var batch: [InputEvent] = []
        batch.reserveCapacity(samples.count * 2 + 2)

        for (index, sample) in samples.enumerated() {
            let pt = sample.preciseLocation(in: view)
            guard let norm = normalizedLocation(of: pt) else { continue }
            let vec = sample.azimuthUnitVector(in: view)
            let tilt = PencilMath.tiltDegrees(
                altitudeRadians: sample.altitudeAngle,
                azimuthDX: vec.dx,
                azimuthDY: vec.dy
            )
            let pressure = phase == .ended ? 0 : PencilMath.normalizedPressure(
                force: sample.force,
                maximumPossibleForce: sample.maximumPossibleForce
            )
            var twist: Float = 0
            if #available(iOS 17.5, *) {
                twist = PencilMath.barrelRollDegrees(rollAngleRadians: sample.rollAngle)
            }
            batch.append(.pen(near: true, pressure: pressure, tiltX: tilt.tiltX, tiltY: tilt.tiltY, twist: twist))
            batch.append(.mouseMove(x: norm.x, y: norm.y, stream: 0))
            if phase == .began && index == 0 {
                batch.append(.mouseDown(button: 0))
            }
        }
        if phase == .ended {
            batch.append(.mouseUp(button: 0))
            batch.append(.pen(near: false, pressure: 0, tiltX: 0, tiltY: 0, twist: 0))
        }
        session.sendInputs(batch)
    }

    private func scheduleLongPressRightClick(at norm: (x: Float, y: Float)) {
        cancelLongPress()
        longPressTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.activeDirectTouch != nil else { return }
                self.longPressTriggered = true
                // Cancel tentative left-press and emit right-click
                self.session.sendInputs([
                    .mouseUp(button: 0),
                    .mouseMove(x: norm.x, y: norm.y, stream: 0),
                    .mouseDown(button: 2),
                    .mouseUp(button: 2),
                ])
                let haptic = UIImpactFeedbackGenerator(style: .medium)
                haptic.impactOccurred()
            }
        }
    }

    private func cancelLongPress() {
        longPressTimer?.invalidate()
        longPressTimer = nil
    }

    private func centroid(of touches: Set<UITouch>) -> CGPoint {
        var sx: CGFloat = 0
        var sy: CGFloat = 0
        for t in touches {
            let p = t.location(in: view)
            sx += p.x
            sy += p.y
        }
        let count = CGFloat(max(1, touches.count))
        return CGPoint(x: sx / count, y: sy / count)
    }

    // MARK: - Optional Hardware Keyboard Support

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var handled = false
        for press in presses {
            if let key = press.key, let macKey = MacKeycode.fromHIDUsage(key.keyCode.rawValue) {
                session.sendInput(.keyDown(keycode: macKey))
                handled = true
            }
        }
        if !handled {
            super.pressesBegan(presses, with: event)
        }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var handled = false
        for press in presses {
            if let key = press.key, let macKey = MacKeycode.fromHIDUsage(key.keyCode.rawValue) {
                session.sendInput(.keyUp(keycode: macKey))
                handled = true
            }
        }
        if !handled {
            super.pressesEnded(presses, with: event)
        }
    }
}

extension FullscreenCanvasController: RTCVideoViewDelegate {
    func videoView(_ videoView: RTCVideoRenderer, didChangeVideoSize size: CGSize) {
        Task { @MainActor [weak self] in
            guard let self, size.width > 0, size.height > 0 else { return }
            self.videoResolution = size
            self.updateCursorLayer(pos: self.session.cursorPos, images: self.session.cursorImages)
        }
    }
}

extension FullscreenCanvasController: UIPencilInteractionDelegate {
    @available(iOS 17.5, *)
    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze) {
        if squeeze.phase == .ended {
            onPencilSqueeze()
        }
    }

    func pencilInteractionDidTap(_ interaction: UIPencilInteraction) {
        // Double-tap on Apple Pencil Pro triggers quick right-click
        session.sendInputs([.mouseDown(button: 2), .mouseUp(button: 2)])
    }
}

/// Hidden UITextField that bridges iPadOS soft keyboard (including Chinese Pinyin,
/// Handwriting, and Dictation) directly into `InputEvent.text` packets.
private final class IMEProxyTextField: UITextField, UITextFieldDelegate {
    var onCommitText: ((String) -> Void)?
    var onDeleteBackward: (() -> Void)?
    var onReturnKey: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        delegate = self
        autocorrectionType = .no
        autocapitalizationType = .none
        spellCheckingType = .no
        smartQuotesType = .no
        smartDashesType = .no
        smartInsertDeleteType = .no
        returnKeyType = .default
        addTarget(self, action: #selector(editingChanged), for: .editingChanged)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func deleteBackward() {
        super.deleteBackward()
        if (text ?? "").isEmpty {
            onDeleteBackward?()
        }
    }

    @objc private func editingChanged() {
        // Only flush committed text once IME composition (markedTextRange) completes.
        guard markedTextRange == nil, let current = text, !current.isEmpty else { return }
        text = ""
        onCommitText?(current)
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        if let current = text, !current.isEmpty {
            text = ""
            onCommitText?(current)
        }
        onReturnKey?()
        return false
    }
}
