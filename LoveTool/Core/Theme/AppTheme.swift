import SwiftUI
import UIKit

enum AppTheme {
    static let blue = Color(hex: "087FF5")
    static let destructive = Color(hex: "F66052")
    static let expense = Color(hex: "27C76F")
    static let income = Color(hex: "F66052")
    static let expenseIcon = Color(hex: "148148")
    static let incomeIcon = Color(hex: "C44A42")
    static let transfer = Color(hex: "F7B91D")
    static let canvas = Color(hex: "F5F5F6")
    static let secondaryText = Color(hex: "8D8D92")
    static let memorySpace = Color(hex: "071322")
    static let memoryPanel = Color(hex: "15253A")
    static let memoryMuted = Color(hex: "9AADC6")
    static let memoryGold = Color(hex: "F2CA78")
    static let memoryGlow = Color(hex: "288EDF")
    static let memoryBeaconCore = Color(hex: "FFF2CF")
    static let memoryLabelText = Color(hex: "EAF0F7")
    static let memoryLabelFontSize: CGFloat = 13
    static let memoryLabelRadius: CGFloat = 9
    static let memoryBeaconHalfCycle: Double = 1.6
    static let cardRadius: CGFloat = 18
}

extension Color {
    init(hex: String) {
        let value = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var integer: UInt64 = 0
        Scanner(string: value).scanHexInt64(&integer)
        let red, green, blue: UInt64
        switch value.count {
        case 3:
            (red, green, blue) = ((integer >> 8) * 17, (integer >> 4 & 0xF) * 17, (integer & 0xF) * 17)
        default:
            (red, green, blue) = (integer >> 16, integer >> 8 & 0xFF, integer & 0xFF)
        }
        self.init(
            .sRGB,
            red: Double(red) / 255,
            green: Double(green) / 255,
            blue: Double(blue) / 255,
            opacity: 1
        )
    }
}

@MainActor
enum HapticFeedback {
    private static let tapGenerator = UIImpactFeedbackGenerator(style: .light)

    static func tap() {
        tapGenerator.impactOccurred(intensity: 0.75)
    }
}

struct TactileButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .brightness(configuration.isPressed ? -0.12 : 0)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { _, isPressed in
                if isPressed { HapticFeedback.tap() }
            }
    }
}

extension ButtonStyle where Self == TactileButtonStyle {
    static var tactile: TactileButtonStyle { TactileButtonStyle() }
}

struct SummaryCard: View {
    let title: String
    let value: String
    let firstFooter: String
    let secondFooter: String
    var tint: Color = AppTheme.expense
    var showsPager = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                Text(title)
                Image(systemName: "arrow.left.arrow.right")
                    .font(.system(size: 10, weight: .bold))
            }
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(tint)
            Text(value)
                .font(.custom("DINAlternate-Bold", size: 32, relativeTo: .title))
                .monospacedDigit()
            HStack(spacing: 22) {
                Text(firstFooter)
                Text(secondFooter)
            }
            .font(.system(size: 13))
            .foregroundStyle(AppTheme.secondaryText)
            .padding(.top, 12)
        }
        .padding(.horizontal, 18)
        .padding(.top, 18)
        .padding(.bottom, 22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white, in: RoundedRectangle(cornerRadius: AppTheme.cardRadius, style: .continuous))
        .overlay(alignment: .bottom) {
            if showsPager {
                HStack(spacing: 5) {
                    Circle().fill(AppTheme.transfer).frame(width: 5, height: 5)
                    Circle().fill(Color(hex: "ECECEE")).frame(width: 5, height: 5)
                    Circle().fill(Color(hex: "ECECEE")).frame(width: 5, height: 5)
                }
                .padding(.bottom, 7)
            }
        }
    }
}

@MainActor
@Observable
final class RowSwipeController {
    var openID: UUID?

    func activate(_ id: UUID) {
        openID = id
    }

    func deactivate(_ id: UUID) {
        if openID == id { openID = nil }
    }

    func closeAll() {
        openID = nil
    }
}

/// Horizontal swipe that yields to vertical scrolling.
struct HorizontalSwipeOffset: ViewModifier {
    @Binding var offset: CGFloat
    @Binding var isDragging: Bool
    let maximumOffset: CGFloat
    var onActivate: () -> Void = {}

    @State private var axis: Axis?
    @State private var dragStartOffset: CGFloat = 0

    private let activationDistance: CGFloat = 20
    private let horizontalBias: CGFloat = 1.6

    func body(content: Content) -> some View {
        content.simultaneousGesture(
            DragGesture(minimumDistance: 16, coordinateSpace: .local)
                .onChanged { value in
                    let dx = value.translation.width
                    let dy = value.translation.height
                    if axis == nil {
                        guard hypot(dx, dy) >= activationDistance else { return }
                        if abs(dx) > abs(dy) * horizontalBias {
                            axis = .horizontal
                            dragStartOffset = offset
                            isDragging = true
                            onActivate()
                        } else {
                            axis = .vertical
                        }
                        return
                    }
                    guard axis == .horizontal else { return }
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        offset = min(0, max(-maximumOffset, dragStartOffset + dx))
                    }
                }
                .onEnded { value in
                    let locked = axis
                    axis = nil
                    isDragging = false
                    defer { dragStartOffset = 0 }
                    guard locked == .horizontal else { return }
                    let predicted = min(0, max(-maximumOffset, dragStartOffset + value.predictedEndTranslation.width))
                    let wasOpen = dragStartOffset < -maximumOffset * 0.5
                    let shouldReveal: Bool
                    if wasOpen {
                        let closing = value.translation.width > 28 || value.predictedEndTranslation.width > 60
                        shouldReveal = !closing && predicted < -maximumOffset * 0.5
                    } else {
                        shouldReveal = predicted < -maximumOffset * 0.34
                    }
                    withAnimation(.interactiveSpring(response: 0.28, dampingFraction: 0.86, blendDuration: 0.12)) {
                        offset = shouldReveal ? -maximumOffset : 0
                    }
                }
        )
    }
}

extension View {
    func horizontalSwipeOffset(
        _ offset: Binding<CGFloat>,
        isDragging: Binding<Bool>,
        maximumOffset: CGFloat,
        onActivate: @escaping () -> Void = {}
    ) -> some View {
        modifier(HorizontalSwipeOffset(
            offset: offset,
            isDragging: isDragging,
            maximumOffset: maximumOffset,
            onActivate: onActivate
        ))
    }
}

struct SwipeActionBlock: View {
    let title: String
    let symbol: String
    let color: Color
    let width: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 17, weight: .medium))
                Text(title).font(.system(size: 12, weight: .medium))
            }
            .foregroundStyle(.white)
            .frame(width: width)
            .frame(maxHeight: .infinity)
            .background(Rectangle().fill(color))
            .contentShape(Rectangle())
        }
        .buttonStyle(SwipeActionButtonStyle())
        .accessibilityLabel(title)
    }
}

private struct SwipeActionButtonStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .onTapGesture(perform: configuration.trigger)
    }
}

struct LedgerRowSwipeActions: View {
    var actionWidth: CGFloat = 64
    var onCopy: () -> Void
    var onRefund: () -> Void
    var onDelete: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            SwipeActionBlock(title: "复制", symbol: "doc.on.doc", color: Color(hex: "8E8E93"), width: actionWidth, action: onCopy)
            SwipeActionBlock(title: "退款", symbol: "arrow.uturn.backward", color: Color(hex: "F4A340"), width: actionWidth, action: onRefund)
            SwipeActionBlock(title: "删除", symbol: "trash", color: AppTheme.destructive, width: actionWidth, action: onDelete)
        }
    }
}

struct SwipeRevealRow<Content: View, Actions: View>: View {
    @Environment(RowSwipeController.self) private var swipeController
    let rowID: UUID
    @Binding var offset: CGFloat
    @Binding var isDragging: Bool
    let maximumOffset: CGFloat
    @ViewBuilder let actions: Actions
    @ViewBuilder let content: Content

    var body: some View {
        let trackedOpenID = swipeController.openID
        SwipeRevealLayout(offset: offset, actionWidth: maximumOffset) {
            content
            if offset < 0 || isDragging {
                actions
                    .frame(width: maximumOffset)
                    .frame(maxHeight: .infinity)
            } else {
                Color.clear
                    .frame(width: maximumOffset)
                    .frame(maxHeight: .infinity)
            }
        }
        .clipped()
        .contentShape(Rectangle())
        .horizontalSwipeOffset(
            $offset,
            isDragging: $isDragging,
            maximumOffset: maximumOffset,
            onActivate: { swipeController.activate(rowID) }
        )
        .onChange(of: trackedOpenID) { _, openID in
            guard openID != rowID, offset != 0 else { return }
            withAnimation(.interactiveSpring(response: 0.28, dampingFraction: 0.86, blendDuration: 0.12)) {
                offset = 0
            }
        }
        .onChange(of: offset) { _, newOffset in
            if abs(newOffset) < 0.5, !isDragging {
                swipeController.deactivate(rowID)
            }
        }
        .onDisappear {
            swipeController.deactivate(rowID)
            offset = 0
        }
    }
}

private struct SwipeRevealLayout: Layout {
    var offset: CGFloat
    var actionWidth: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let contentSize = subviews[0].sizeThatFits(proposal)
        return CGSize(width: proposal.width ?? contentSize.width, height: contentSize.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count >= 2 else { return }
        subviews[0].place(
            at: CGPoint(x: bounds.minX + offset, y: bounds.minY),
            anchor: .topLeading,
            proposal: ProposedViewSize(width: bounds.width, height: bounds.height)
        )
        subviews[1].place(
            at: CGPoint(x: bounds.maxX + offset, y: bounds.minY),
            anchor: .topLeading,
            proposal: ProposedViewSize(width: actionWidth, height: bounds.height)
        )
    }

    var animatableData: CGFloat {
        get { offset }
        set { offset = newValue }
    }
}
