import SwiftUI

struct PaneWidths {
    static let divider: CGFloat = 10
    let list: CGFloat
    let preview: CGFloat

    init(width: CGFloat, fraction: Double, translation: CGFloat = 0) {
        let available = width - Self.divider
        let upper = available - 350
        let start = min(upper, max(480, (available * fraction).rounded()))
        list = min(upper, max(480, start + translation))
        preview = available - list
    }
}

struct LibrarySplit<Rows: View, DetailPane: View>: View {
    @ViewBuilder let rows: () -> Rows
    @ViewBuilder let detail: () -> DetailPane
    @AppStorage("libraryListFraction") private var fraction = 0.56
    @GestureState private var translation: CGFloat = 0
    @State private var hovering = false

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let panes = PaneWidths(width: width, fraction: fraction, translation: translation)
            HStack(spacing: 0) {
                rows().frame(width: panes.list, height: geometry.size.height)
                ZStack {
                    Rectangle().fill(.quaternary.opacity(0.35))
                    Divider()
                    Capsule().fill(hovering || translation != 0 ? Color.accentColor : Color.secondary.opacity(0.65))
                        .frame(width: 4, height: 34)
                }
                .frame(width: PaneWidths.divider, height: geometry.size.height)
                .contentShape(Rectangle())
                .onHover { inside in
                    hovering = inside
                    if inside { NSCursor.resizeLeftRight.set() } else { NSCursor.arrow.set() }
                }
                .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .updating($translation) { value, state, _ in state = value.translation.width }
                    .onEnded { value in
                        let result = PaneWidths(width: width, fraction: fraction,
                                                translation: value.translation.width)
                        fraction = result.list / (result.list + result.preview)
                    })
                .onTapGesture(count: 2) { fraction = 0.56 }
                .help("Drag to resize. Double-click to reset.")
                .accessibilityLabel("Resize library and preview")
                .accessibilityAdjustableAction { direction in
                    let step: CGFloat = direction == .increment ? 24 : -24
                    let result = PaneWidths(width: width, fraction: fraction, translation: step)
                    fraction = result.list / (result.list + result.preview)
                }
                detail().frame(width: panes.preview, height: geometry.size.height)
                    .background(.quaternary.opacity(0.35))
            }
        }
    }
}
