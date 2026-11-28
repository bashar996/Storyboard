import UIKit
import PencilKit
import SwiftUI
import Observation

enum SketchTool: String, CaseIterable, Identifiable {
    case pen, pencil, marker, eraser
    var id: String { rawValue }
    var title: String {
        switch self {
        case .pen: return "Pen (B)"
        case .pencil: return "Pencil — tilt to shade (P)"
        case .marker: return "Marker (M)"
        case .eraser: return "Eraser (E)"
        }
    }
    var symbol: String {
        switch self {
        case .pen: return "pencil.tip"
        case .pencil: return "pencil"
        case .marker: return "highlighter"
        case .eraser: return "eraser"
        }
    }
    var key: Character {
        switch self { case .pen: return "b"; case .pencil: return "p"; case .marker: return "m"; case .eraser: return "e" }
    }
    var baseSize: CGFloat {
        switch self { case .pen: return 3; case .pencil: return 2.4; case .marker: return 20; case .eraser: return 26 }
    }
}

struct SketchSize: Identifiable, Equatable {
    let k: CGFloat, d: CGFloat, title: String
    var id: CGFloat { k }
    static let all = [SketchSize(k: 0.55, d: 5, title: "Fine"), SketchSize(k: 1, d: 9, title: "Medium"), SketchSize(k: 1.9, d: 14, title: "Bold")]
}

struct SketchColor: Identifiable, Equatable {
    let hex: UInt32, title: String
    var id: UInt32 { hex }
    static let all = [SketchColor(hex: 0x1F1D1A, title: "Ink"), SketchColor(hex: 0x7A746A, title: "Graphite"),
                      SketchColor(hex: 0xB23A22, title: "Red"), SketchColor(hex: 0x2F4A63, title: "Blue")]
}

/// State shared between the SwiftUI sketch chrome and the UIKit canvas.
@MainActor
@Observable
final class SketchController {
    var tool: SketchTool = .pen { didSet { if oldValue != tool { if oldValue != .eraser || tool != .eraser { previousTool = oldValue }; host?.applyTool() } } }
    var size: CGFloat = 1 { didSet { host?.applyTool() } }
    var color: UInt32 = 0x1F1D1A { didSet { host?.applyTool() } }
    var thirds = true { didSet { host?.thirdsView.isHidden = !thirds } }
    var onion = false { didSet { host?.refreshOnion() } }
    var pencilOnly: Bool = UIPencilInteraction.prefersPencilOnlyDrawing { didSet { host?.applyPolicy() } }
    var canUndo = false
    var canRedo = false
    var dirty = false
    var zoomed = false
    @ObservationIgnored var pencilToggleTouched = false
    @ObservationIgnored var previousTool: SketchTool = .pen
    @ObservationIgnored weak var host: SketchHostView?
    @ObservationIgnored var onTwoFingerUndo: (() -> Void)?

    /// Line width in drawing space: base × size × 1.6 (canvas long edge is 1440).
    var width: CGFloat { tool.baseSize * size * 1.6 }

    func undo() { host?.canvas.undoManager?.undo(); refreshUndo() }
    func redo() { host?.canvas.undoManager?.redo(); refreshUndo() }
    func clear() { host?.clear() }
    func resetZoom() { host?.resetZoom() }
    func refreshUndo() {
        canUndo = host?.canvas.undoManager?.canUndo ?? false
        canRedo = host?.canvas.undoManager?.canRedo ?? false
    }
    func toggleEraser() { tool = tool == .eraser ? previousTool : .eraser }
    func cycleSize() {
        let i = SketchSize.all.firstIndex { $0.k == size } ?? 1
        size = SketchSize.all[(i + 1) % SketchSize.all.count].k
    }
    func stepSize(_ d: Int) {
        let i = SketchSize.all.firstIndex { $0.k == size } ?? 1
        size = SketchSize.all[max(0, min(SketchSize.all.count - 1, i + d))].k
    }
    func cycleColor() {
        let i = SketchColor.all.firstIndex { $0.hex == color } ?? 0
        color = SketchColor.all[(i + 1) % SketchColor.all.count].hex
        if tool == .eraser { tool = previousTool }
    }
}

/// PKCanvasView with its own undo stack, so sketch strokes never mix with board edits.
final class SketchCanvasView: PKCanvasView {
    private let ownUndo = UndoManager()
    override var undoManager: UndoManager? { ownUndo }
}

/// Paper + photo underneath, onion skin, PencilKit ink, thirds guide and hover ring,
/// all kept aligned while the user pinches to zoom.
final class SketchHostView: UIView, PKCanvasViewDelegate, UIPencilInteractionDelegate, UIGestureRecognizerDelegate {
    let bgView = UIImageView()
    let onionView = UIImageView()
    let canvas = SketchCanvasView()
    let thirdsView = ThirdsUIView()
    let ring = UIView()
    let drawingSize: CGSize
    weak var controller: SketchController?
    private var lastFit: CGFloat = 0
    private var onionImage: UIImage?
    var legacyVisible = true { didSet { refreshBackground() } }
    private var photo: UIImage?
    private var legacyInk: UIImage?

    init(controller: SketchController, drawingSize: CGSize) {
        self.controller = controller
        self.drawingSize = drawingSize
        super.init(frame: .zero)
        overrideUserInterfaceStyle = .light
        clipsToBounds = true
        backgroundColor = T.sketchPaper

        bgView.contentMode = .scaleToFill
        onionView.contentMode = .scaleAspectFill
        onionView.clipsToBounds = true
        onionView.alpha = 0.26
        onionView.layer.compositingFilter = "multiplyBlendMode"
        onionView.isHidden = true
        thirdsView.isUserInteractionEnabled = false
        thirdsView.backgroundColor = .clear
        ring.isUserInteractionEnabled = false
        ring.isHidden = true
        ring.layer.borderWidth = 1.5
        ring.layer.borderColor = UIColor(hex: 0x1F1D1A, alpha: 0.55).cgColor
        ring.layer.shadowColor = UIColor(hex: 0xFBF9F4).cgColor
        ring.layer.shadowOpacity = 0.7
        ring.layer.shadowRadius = 1
        ring.layer.shadowOffset = .zero

        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.overrideUserInterfaceStyle = .light
        canvas.contentInsetAdjustmentBehavior = .never
        canvas.showsVerticalScrollIndicator = false
        canvas.showsHorizontalScrollIndicator = false
        canvas.bouncesZoom = true
        canvas.delegate = self

        addSubview(bgView); addSubview(onionView); addSubview(canvas); addSubview(thirdsView); addSubview(ring)

        // Two-finger tap = undo (works in Pencil-only mode and with finger drawing).
        let twoTap = UITapGestureRecognizer(target: self, action: #selector(twoFingerTap))
        twoTap.numberOfTouchesRequired = 2
        twoTap.cancelsTouchesInView = false
        twoTap.delegate = self
        canvas.addGestureRecognizer(twoTap)

        // The first Apple Pencil touch switches on "Pencil only" (palm rejection), unless the user chose otherwise.
        let observer = TouchKindObserver { [weak self] type in
            guard type == .pencil, let c = self?.controller, !c.pencilToggleTouched, !c.pencilOnly else { return }
            c.pencilOnly = true
        }
        observer.delegate = self
        addGestureRecognizer(observer)

        let hover = UIHoverGestureRecognizer(target: self, action: #selector(hovered(_:)))
        addGestureRecognizer(hover)

        let pencil = UIPencilInteraction(delegate: self)
        addInteraction(pencil)

        applyPolicy()
        applyTool()
    }

    required init?(coder: NSCoder) { fatalError() }

    // MARK: Content

    func load(photo: UIImage?, legacyInk: UIImage?, drawing: PKDrawing?, onion: UIImage?) {
        self.photo = photo
        self.legacyInk = legacyInk
        legacyVisible = true
        onionImage = onion
        canvas.drawing = drawing ?? PKDrawing()
        canvas.undoManager?.removeAllActions()
        refreshBackground()
        refreshOnion()
        controller?.dirty = false
        controller?.refreshUndo()
    }

    func refreshBackground() {
        bgView.image = FrameRenderer.background(photo: photo, legacyInk: legacyVisible ? legacyInk : nil, size: drawingSize)
    }

    func refreshOnion() {
        onionView.image = onionImage
        onionView.isHidden = !(controller?.onion ?? false) || onionImage == nil
    }

    func applyTool() {
        guard let c = controller else { return }
        let w = c.width
        switch c.tool {
        case .eraser:
            canvas.tool = PKEraserTool(.bitmap, width: w)
        case .pen, .pencil, .marker:
            let ink: PKInkingTool.InkType = c.tool == .pen ? .pen : c.tool == .pencil ? .pencil : .marker
            let r = ink.validWidthRange
            canvas.tool = PKInkingTool(ink, color: UIColor(hex: c.color), width: min(r.upperBound, max(r.lowerBound, w)))
        }
    }

    func applyPolicy() {
        canvas.drawingPolicy = (controller?.pencilOnly ?? false) ? .pencilOnly : .anyInput
    }

    func clear() {
        let old = canvas.drawing
        let oldLegacy = legacyVisible
        guard !old.strokes.isEmpty || (legacyInk != nil && legacyVisible) else { return }
        setDrawing(PKDrawing(), legacy: false, undoing: (old, oldLegacy))
    }

    private func setDrawing(_ d: PKDrawing, legacy: Bool, undoing old: (PKDrawing, Bool)) {
        canvas.undoManager?.registerUndo(withTarget: self) { h in
            h.setDrawing(old.0, legacy: old.1, undoing: (h.canvas.drawing, h.legacyVisible))
        }
        canvas.drawing = d
        legacyVisible = legacy
        controller?.dirty = true
        controller?.refreshUndo()
    }

    var hasLegacyInk: Bool { legacyInk != nil && legacyVisible }

    // MARK: Zoom & layout

    private var fitScale: CGFloat { bounds.width / drawingSize.width }

    override func layoutSubviews() {
        super.layoutSubviews()
        canvas.frame = bounds
        guard bounds.width > 1 else { return }
        let fit = fitScale
        if abs(fit - lastFit) > 0.0001 {
            let rel = lastFit > 0 ? canvas.zoomScale / lastFit : 1
            canvas.minimumZoomScale = fit
            canvas.maximumZoomScale = fit * 5
            canvas.zoomScale = fit * max(1, rel)
            lastFit = fit
        }
        updateContentSize()
        syncLayers()
    }

    private func updateContentSize() {
        canvas.contentSize = CGSize(width: drawingSize.width * canvas.zoomScale, height: drawingSize.height * canvas.zoomScale)
    }

    private func syncLayers() {
        let r = CGRect(x: -canvas.contentOffset.x, y: -canvas.contentOffset.y,
                       width: drawingSize.width * canvas.zoomScale, height: drawingSize.height * canvas.zoomScale)
        bgView.frame = r; onionView.frame = r; thirdsView.frame = r
    }

    func resetZoom() {
        canvas.setZoomScale(fitScale, animated: true)
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        updateContentSize(); syncLayers()
        let z = canvas.zoomScale > fitScale * 1.01
        if controller?.zoomed != z { controller?.zoomed = z }
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) { syncLayers() }

    // MARK: PencilKit

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        controller?.dirty = true
        controller?.refreshUndo()
    }

    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) { ring.isHidden = true }

    // MARK: Gestures

    @objc private func twoFingerTap() {
        guard canvas.undoManager?.canUndo == true else { return }
        controller?.undo()
        controller?.onTwoFingerUndo?()
    }

    @objc private func hovered(_ g: UIHoverGestureRecognizer) {
        // Apple Pencil hover gets PencilKit's own preview; show the brush ring for pointer/trackpad.
        guard g.zOffset == 0, let c = controller else { ring.isHidden = true; return }
        switch g.state {
        case .began, .changed:
            let d = max(6, c.width * canvas.zoomScale)
            ring.bounds = CGRect(x: 0, y: 0, width: d, height: d)
            ring.layer.cornerRadius = d / 2
            ring.center = g.location(in: self)
            ring.isHidden = false
        default:
            ring.isHidden = true
        }
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

    // MARK: Apple Pencil double-tap / squeeze

    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveTap tap: UIPencilInteraction.Tap) {
        perform(UIPencilInteraction.preferredTapAction)
    }

    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze) {
        guard squeeze.phase == .ended else { return }
        perform(UIPencilInteraction.preferredSqueezeAction)
    }

    private func perform(_ action: UIPencilPreferredAction) {
        guard let c = controller else { return }
        switch action {
        case .switchEraser: c.toggleEraser()
        case .switchPrevious: c.tool = c.previousTool
        case .showColorPalette: c.cycleColor()
        case .showInkAttributes: c.cycleSize()
        default: break
        }
    }
}

/// Passive recognizer that reports the touch type and never recognizes.
final class TouchKindObserver: UIGestureRecognizer {
    let onTouch: (UITouch.TouchType) -> Void
    init(_ onTouch: @escaping (UITouch.TouchType) -> Void) {
        self.onTouch = onTouch
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        for t in touches { onTouch(t.type) }
        state = .failed
    }
}

final class ThirdsUIView: UIView {
    override func draw(_ rect: CGRect) {
        UIColor(hex: 0x1F1D1A, alpha: 0.1).setFill()
        for f in [1.0 / 3, 2.0 / 3] {
            UIRectFill(CGRect(x: bounds.width * f, y: 0, width: 1, height: bounds.height))
            UIRectFill(CGRect(x: 0, y: bounds.height * f, width: bounds.width, height: 1))
        }
    }
    override func layoutSubviews() { super.layoutSubviews(); setNeedsDisplay() }
}

struct SketchCanvas: UIViewRepresentable {
    let controller: SketchController
    let drawingSize: CGSize

    func makeUIView(context: Context) -> SketchHostView {
        let v = SketchHostView(controller: controller, drawingSize: drawingSize)
        controller.host = v
        return v
    }
    func updateUIView(_ v: SketchHostView, context: Context) {}
}
