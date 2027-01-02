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
        guard count > 1 else { return count == 1 ? [CGSize(width: fanRadius, height: 0)] : [] }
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

private struct SpeedDialHitAreasKey: PreferenceKey {
    static let defaultValue: [CGRect] = []
    static func reduce(value: inout [CGRect], nextValue: () -> [CGRect]) { value = nextValue() }
}

struct EdgeSpeedDial: View {
    let items: [SpeedDialItem]
    let onCommand: (String) -> Void
    /// Reports the interactive rectangles (local geometry coordinates of the safe area)
    /// for hosts that need to pass touches through to an engine view underneath.
    var onHitAreas: (([CGRect]) -> Void)?

    @State private var side: SpeedDialSide
    @State private var yRatio: CGFloat
    @State private var isExpanded = false
    @State private var isDragging = false
    @State private var dragOffset: CGSize = .zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(items: [SpeedDialItem], onCommand: @escaping (String) -> Void, onHitAreas: (([CGRect]) -> Void)? = nil) {
        self.items = items
        self.onCommand = onCommand
        self.onHitAreas = onHitAreas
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
        // The view itself already lives inside the safe area (SwiftUI lays overlays
        // out inside it), so the geometry bounds are the safe rectangle.
        GeometryReader { geometry in
            let safe = CGRect(origin: .zero, size: geometry.size)
            let docked = SpeedDialGeometry.anchor(side: side, yRatio: yRatio, in: safe)
            let current = isDragging ? mainCenter(in: safe) : docked
            let centers = SpeedDialGeometry.childCenters(count: items.count, side: side, anchor: docked, in: safe)
            let hitAreas: [CGRect] = isExpanded
                ? [CGRect(x: -10000, y: -10000, width: 20000, height: 20000)]
                : [CGRect(x: current.x - 120, y: current.y - 120, width: 240, height: 240)]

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
            .preference(key: SpeedDialHitAreasKey.self, value: hitAreas)
        }
        .onPreferenceChange(SpeedDialHitAreasKey.self) { rects in
            onHitAreas?(rects)
        }
    }

    private func mainButton(current: CGPoint, safe: CGRect) -> some View {
        ZStack {
            Button {
                toggle()
            } label: {
                Image(systemName: isExpanded ? "xmark" : "slider.horizontal.3")
                    .font(.system(size: 23, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.primary)
                    .frame(width: SpeedDialGeometry.mainDiameter, height: SpeedDialGeometry.mainDiameter)
                    .contentShape(.circle)
                    .speedDialCircleGlass(interactive: true)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("游戏悬浮菜单")
            .accessibilityValue(isExpanded ? "已展开" : "已收起")
            .accessibilityIdentifier("edge-fab-main")

            // Drag and tap live on their own layer above the Button so the Button's
            // internal gesture never competes with a press-then-drag (XCUITest, touch drag).
            Color.clear
                .frame(width: SpeedDialGeometry.mainDiameter + 16, height: SpeedDialGeometry.mainDiameter + 16)
                .contentShape(.circle)
                .gesture(
                    DragGesture(minimumDistance: 5, coordinateSpace: .global)
                        .onChanged { value in
                            if !isDragging {
                                NSLog("SpeedDial drag began loc=%.1f,%.1f", Double(value.location.x), Double(value.location.y))
                                if isExpanded { withAnimation(animation) { isExpanded = false } }
                                isDragging = true
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            }
                            dragOffset = value.translation
                        }
                        .onEnded { value in
                            NSLog("SpeedDial drag ended t=%.1f,%.1f", Double(value.translation.width), Double(value.translation.height))
                            let released = mainCenter(in: safe)
                            withAnimation(.spring(response: 0.34, dampingFraction: 0.74)) {
                                release(point: released, in: safe)
                            }
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        }
                )
                .onTapGesture { NSLog("SpeedDial tap"); toggle() }
                .accessibilityHidden(true)
        }
        .scaleEffect(isDragging ? 1.08 : 1)
        .position(current)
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

// MARK: - Hosting inside an engine-owned SDL window (KiriKiri Z)

/// A container that lets touches fall through to the engine view underneath
/// everywhere except the rectangles the SwiftUI dial reports as interactive.
final class SpeedDialPassthroughView: UIView {
    /// Interactive rectangles reported by the SwiftUI dial in the safe-area coordinate
    /// space of the hosted view.
    var localAreas: [CGRect] = []
    /// Offset of the SwiftUI safe-area origin inside this container (from layout).
    var safeOrigin: CGPoint = .zero

    override func layoutSubviews() {
        super.layoutSubviews()
        // SwiftUI lays its root out inside the window's safe area, so the geometry
        // this view reports starts after the window insets. The window itself is
        // the reliable source for them; a child hosting view often reports zero.
        let insets = window?.safeAreaInsets ?? .zero
        safeOrigin = CGPoint(x: insets.left, y: insets.top)
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if !localAreas.isEmpty {
            let insetLocal = CGPoint(x: point.x - safeOrigin.x, y: point.y - safeOrigin.y)
            // Accept the raw point too in case the hosted view reported coordinates
            // that already include the safe-area origin.
            let matches = localAreas.contains { $0.contains(insetLocal) || $0.contains(point) }
            NSLog("SpeedDial hitTest p=%.1f,%.1f origin=%.1f,%.1f areas=%d match=%d", Double(point.x), Double(point.y),
                  Double(safeOrigin.x), Double(safeOrigin.y), localAreas.count, matches ? 1 : 0)
            guard matches else { return nil }
        }
        return super.hitTest(point, with: event)
    }
}

final class EngineSpeedDialHost {
    private var child: UIHostingController<EdgeSpeedDial>?
    private var container: SpeedDialPassthroughView?
    private weak var parent: UIViewController?
    private weak var parentWindow: UIWindow?

    var isInstalled: Bool { child != nil }

    func install(in window: UIWindow, items: [SpeedDialItem], onCommand: @escaping (String) -> Void) {
        guard child == nil else { return }
        let container = SpeedDialPassthroughView(frame: window.bounds)
        container.backgroundColor = .clear
        container.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        let host = UIHostingController(rootView: EdgeSpeedDial(items: items, onCommand: onCommand, onHitAreas: { [weak container] rects in
            container?.localAreas = rects
        }))
        host.view.backgroundColor = .clear
        host.view.frame = container.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.view.isUserInteractionEnabled = true
        container.addSubview(host.view)
        let root = window.rootViewController
        if let root {
            root.addChild(host)
            root.view.addSubview(container)
            host.didMove(toParent: root)
            container.frame = root.view.bounds
            parent = root
        } else {
            window.addSubview(container)
        }
        self.container = container
        self.child = host
        self.parentWindow = window
        let insets = window.safeAreaInsets
        NSLog("SpeedDial installed window=%.0fx%.0f insets=%.0f,%.0f root=%@ user=%@", Double(window.bounds.width),
              Double(window.bounds.height), Double(insets.left), Double(insets.top),
              root.map { String(describing: type(of: $0)) } ?? "nil",
              root?.view.isUserInteractionEnabled == true ? "on" : "off")
    }

    func uninstall() {
        child?.willMove(toParent: nil)
        child?.view.removeFromSuperview()
        child?.removeFromParent()
        container?.removeFromSuperview()
        child = nil
        container = nil
        parent = nil
        parentWindow = nil
    }
}

extension View {
    /// Presents the unified liquid-glass speed dial over the screen content.
    func edgeSpeedDial(items: [SpeedDialItem], onCommand: @escaping (String) -> Void) -> some View {
        overlay { EdgeSpeedDial(items: items, onCommand: onCommand) }
    }
}
