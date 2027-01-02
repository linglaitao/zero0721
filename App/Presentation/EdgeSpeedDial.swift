import SwiftUI
import UIKit

// MARK: - Model and pure geometry (unit-testable without rendering)

enum SpeedDialSide: String {
    case left, right
}

struct SpeedDialItem: Identifiable, Equatable {
    let id: String
    let title: String
    let symbol: String
    let accessibilityID: String
    var command: String { id }
}

enum SpeedDialGeometry {
    static let mainDiameter: CGFloat = 58
    static let childDiameter: CGFloat = 50
    static let edgeMargin: CGFloat = 8
    static let fanRadius: CGFloat = 118
    static let fanSpreadDegrees: CGFloat = 112

    /// Nearest horizontal edge from a released point.
    static func side(forReleaseX x: CGFloat, width: CGFloat) -> SpeedDialSide {
        x < width / 2 ? .left : .right
    }

    /// Anchor inside the safe rectangle for a persisted side and relative vertical position.
    static func anchor(side: SpeedDialSide, yRatio: CGFloat, in safe: CGRect) -> CGPoint {
        let half = mainDiameter / 2 + edgeMargin
        let x = side == .left ? safe.minX + half : safe.maxX - half
        let clampedY = min(max(safe.minY + half, safe.minY + yRatio * safe.height), safe.maxY - half)
        return CGPoint(x: x, y: clampedY)
    }

    static func clampedRatio(y: CGFloat, in safe: CGRect) -> CGFloat {
        guard safe.height > 0 else { return 0.5 }
        return min(1, max(0, (y - safe.minY) / safe.height))
    }

    /// Fan offsets relative to the main button center. On the left edge children fan
    /// to the right; on the right edge they fan to the left, top item first.
    static func childOffsets(count: Int) -> [CGSize] {
        guard count > 1 else { return count == 1 ? [CGSize(width: SpeedDialGeometry.fanRadius, height: 0)] : [] }
        let spread = min(fanSpreadDegrees, CGFloat(count - 1) * 32)
        return (0..<count).map { index in
            let fraction = CGFloat(index) / CGFloat(count - 1)
            let degrees = -spread / 2 + spread * fraction
            let radians = degrees * .pi / 180
            return CGSize(width: cos(radians) * fanRadius, height: sin(radians) * fanRadius)
        }
    }

    static func childCenters(count: Int, side: SpeedDialSide, anchor: CGPoint, in safe: CGRect) -> [CGPoint] {
        let direction: CGFloat = side == .left ? 1 : -1
        let margin = childDiameter / 2 + edgeMargin
        return childOffsets(count: count).map { offset in
            let rawX = anchor.x + direction * offset.width
            let rawY = anchor.y + offset.height
            let x = min(max(rawX, safe.minX + margin), safe.maxX - margin)
            let y = min(max(rawY, safe.minY + margin), safe.maxY - margin)
            return CGPoint(x: x, y: y)
        }
    }
}

// MARK: - Liquid glass surfaces

private extension View {
    @ViewBuilder
    func speedDialCircleGlass(interactive: Bool) -> some View {
        if #available(iOS 26.0, *) {
            if interactive {
                self.glassEffect(.regular.interactive(), in: Circle())
            } else {
                self.glassEffect(.regular, in: Circle())
            }
        } else {
            self.background(.ultraThinMaterial, in: Circle())
                .overlay {
                    Circle().strokeBorder(Color.white.opacity(0.32), lineWidth: 0.8)
                }
                .shadow(color: Color.black.opacity(0.28), radius: 14, x: 0, y: 6)
        }
    }

    @ViewBuilder
    func speedDialPillGlass() -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in: Capsule())
        } else {
            self.background(.ultraThinMaterial, in: Capsule())
                .overlay {
                    Capsule().strokeBorder(Color.white.opacity(0.24), lineWidth: 0.7)
                }
                .shadow(color: Color.black.opacity(0.22), radius: 8, x: 0, y: 3)
        }
    }
}

// MARK: - The Speed Dial view (expanded/drag/docked state kept separately)

struct EdgeSpeedDial: View {
    let items: [SpeedDialItem]
    let onCommand: (String) -> Void

    @State private var side: SpeedDialSide
    @State private var yRatio: CGFloat
    @State private var isExpanded = false
    @State private var isDragging = false
    @State private var dragOffset: CGSize = .zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(items: [SpeedDialItem], onCommand: @escaping (String) -> Void) {
        self.items = items
        self.onCommand = onCommand
        let defaults = UserDefaults.standard
        let savedSide = defaults.string(forKey: "speedDial.side") ?? SpeedDialSide.right.rawValue
        _side = State(initialValue: SpeedDialSide(rawValue: savedSide) ?? .right)
        let storedRatio = defaults.object(forKey: "speedDial.yRatio") as? NSNumber
        _yRatio = State(initialValue: storedRatio.map { CGFloat($0.doubleValue) } ?? 0.56)
    }

    private func mainCenter(in safe: CGRect) -> CGPoint {
        let base = SpeedDialGeometry.anchor(side: side, yRatio: yRatio, in: safe)
        return CGPoint(x: base.x + dragOffset.width, y: base.y + dragOffset.height)
    }

    private func release(point: CGPoint, in safe: CGRect) {
        let nextSide = SpeedDialGeometry.side(forReleaseX: point.x, width: safe.width)
        let nextYRatio = SpeedDialGeometry.clampedRatio(y: point.y, in: safe)
        side = nextSide
        yRatio = nextYRatio
        dragOffset = .zero
        isDragging = false
        let defaults = UserDefaults.standard
        defaults.set(nextSide.rawValue, forKey: "speedDial.side")
        defaults.set(Double(nextYRatio), forKey: "speedDial.yRatio")
    }

    var body: some View {
        GeometryReader { geometry in
            let insets = geometry.safeAreaInsets
            let safe = CGRect(
                x: insets.leading,
                y: insets.top,
                width: max(0, geometry.size.width - insets.leading - insets.trailing),
                height: max(0, geometry.size.height - insets.top - insets.bottom)
            )
            let docked = SpeedDialGeometry.anchor(side: side, yRatio: yRatio, in: safe)
            let current = isDragging ? mainCenter(in: safe) : docked
            let centers = SpeedDialGeometry.childCenters(count: items.count, side: side, anchor: docked, in: safe)

            ZStack(alignment: .topLeading) {
                if isExpanded {
                    Color.white.opacity(0.001)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .ignoresSafeArea()
                        .contentShape(.rect)
                        .onTapGesture { collapse() }
                        .accessibilityIdentifier("edge-fab-scrim")
                }

                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    let origin = isDragging ? mainCenter(in: safe) : current
                    let target = isExpanded ? centers[index] : origin
                    Button {
                        haptic()
                        withAnimation(animation) { isExpanded = false }
                        onCommand(item.command)
                    } label: {
                        let circle = Image(systemName: item.symbol)
                            .font(.system(size: 20, weight: .medium))
                            .frame(width: SpeedDialGeometry.childDiameter, height: SpeedDialGeometry.childDiameter)
                            .speedDialCircleGlass(interactive: false)
                        let pill = Text(item.title)
                            .font(.subheadline.weight(.medium))
                            .lineLimit(1)
                            .frame(width: 92)
                            .padding(.vertical, 7)
                            .speedDialPillGlass()
                        HStack(spacing: 8) {
                            if side == .left {
                                circle
                                pill
                            } else {
                                pill
                                circle
                            }
                        }
                        .padding(4)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.title)
                    .accessibilityIdentifier(item.accessibilityID)
                    .position(x: target.x + (side == .left ? 50 : -50), y: target.y)
                    .scaleEffect(isExpanded ? 1 : 0.35)
                    .opacity(isExpanded ? 1 : 0)
                    .allowsHitTesting(isExpanded && !isDragging)
                    .zIndex(Double(items.count - index))
                    .animation(staggeredAnimation(index: index, expanding: isExpanded), value: isExpanded)
                }

                mainButton(current: current, safe: safe)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .accessibilityIdentifier("edge-fab-touch")
        }
        .ignoresSafeArea()
    }

    private func mainButton(current: CGPoint, safe: CGRect) -> some View {
        Image(systemName: isExpanded ? "xmark" : "slider.horizontal.3")
            .font(.system(size: 23, weight: .semibold))
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(.primary)
            .frame(width: SpeedDialGeometry.mainDiameter, height: SpeedDialGeometry.mainDiameter)
            .contentShape(.circle)
            .speedDialCircleGlass(interactive: true)
            .scaleEffect(isDragging ? 1.08 : 1)
            .position(current)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("游戏悬浮菜单")
            .accessibilityAddTraits(.isButton)
            .accessibilityValue(isExpanded ? "已展开" : "已收起")
            .accessibilityIdentifier("edge-fab-main")
            .accessibilityAction(.default) { toggle() }
            .gesture(
                DragGesture(minimumDistance: 5, coordinateSpace: .global)
                    .onChanged { value in
                        if !isDragging {
                            if isExpanded { withAnimation(animation) { isExpanded = false } }
                            isDragging = true
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        }
                        dragOffset = value.translation
                    }
                    .onEnded { _ in
                        let released = mainCenter(in: safe)
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.74)) {
                            release(point: released, in: safe)
                        }
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    }
            )
            .onTapGesture { toggle() }
            .zIndex(100)
    }

    private var animation: Animation {
        reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.34, dampingFraction: 0.78)
    }

    private func staggeredAnimation(index: Int, expanding: Bool) -> Animation {
        if reduceMotion { return .easeOut(duration: 0.12) }
        let step = expanding ? Double(index) * 0.035 : Double(max(0, items.count - 1 - index)) * 0.024
        return .spring(response: 0.34, dampingFraction: 0.74).delay(step)
    }

    private func toggle() {
        guard !isDragging else { return }
        haptic()
        withAnimation(animation) { isExpanded.toggle() }
    }

    private func collapse() {
        guard isExpanded else { return }
        withAnimation(animation) { isExpanded = false }
    }

    private func haptic() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}

// MARK: - In-app pass-through overlay window (above SDL's own UIWindow)

private final class SpeedDialWindow: UIWindow {
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard let root = rootViewController?.view else { return false }
        let local = convert(point, to: root)
        guard root.bounds.contains(local), let hit = root.hitTest(local, with: event) else { return false }
        // Touches outside visible subviews (main circle, child pills, expanded
        // scrim) pass straight through to the game window underneath.
        return hit !== root
    }

    override func makeKey() {
        // Never steal keyboard focus from the game window.
    }
}

@MainActor
private final class SpeedDialHostController: UIHostingController<EdgeSpeedDial> {
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .allButUpsideDown }
    override var shouldAutorotate: Bool { true }
}

@MainActor
private final class SpeedDialOverlayHost {
    private var window: SpeedDialWindow?
    private var pendingItems: [SpeedDialItem] = []
    private var pendingCommand: ((String) -> Void)?
    private var tornDown = false

    func configure(items: [SpeedDialItem], onCommand: @escaping (String) -> Void) {
        tornDown = false
        pendingItems = items
        pendingCommand = onCommand
        applyIfNeeded()
    }

    func applyIfNeeded() {
        guard !tornDown, let onCommand = pendingCommand else { return }
        update(items: pendingItems, onCommand: onCommand)
    }

    private func update(items: [SpeedDialItem], onCommand: @escaping (String) -> Void) {
        guard !items.isEmpty else {
            teardown()
            return
        }
        let view = EdgeSpeedDial(items: items, onCommand: onCommand)
        if let host = window?.rootViewController as? SpeedDialHostController {
            host.rootView = view
            return
        }
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive })
            ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }

        let controller = SpeedDialHostController(rootView: view)
        controller.view.backgroundColor = .clear
        let window = SpeedDialWindow(windowScene: scene)
        window.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.normal.rawValue + 60)
        window.backgroundColor = .clear
        window.rootViewController = controller
        window.isHidden = false
        window.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        self.window = window
    }

    func teardown() {
        tornDown = true
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
    }
}

private final class SpeedDialAnchorView: UIView {
    var onAttach: (() -> Void)?
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { onAttach?() }
    }
}

private struct SpeedDialBridge: UIViewRepresentable {
    let items: [SpeedDialItem]
    let onCommand: (String) -> Void

    func makeUIView(context: Context) -> SpeedDialAnchorView {
        let view = SpeedDialAnchorView(frame: .zero)
        view.isUserInteractionEnabled = false
        view.isHidden = true
        let host = context.coordinator
        view.onAttach = { [weak view, weak host] in
            guard view?.window != nil else { return }
            Task { @MainActor in host?.applyIfNeeded() }
        }
        return view
    }

    func updateUIView(_ uiView: SpeedDialAnchorView, context: Context) {
        context.coordinator.configure(items: items, onCommand: onCommand)
    }

    static func dismantleUIView(_ uiView: SpeedDialAnchorView, coordinator: SpeedDialOverlayHost) {
        coordinator.teardown()
    }

    func makeCoordinator() -> SpeedDialOverlayHost { SpeedDialOverlayHost() }
}

extension View {
    /// Presents the unified liquid-glass speed dial above every game window.
    func edgeSpeedDial(items: [SpeedDialItem], onCommand: @escaping (String) -> Void) -> some View {
        background(SpeedDialBridge(items: items, onCommand: onCommand))
    }
}
