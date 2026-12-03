import SwiftUI
import AppKit

public enum AnnotationTool: String, CaseIterable, Identifiable, Sendable {
    case arrow
    case rect
    case pen
    case highlighter
    case blur

    public var id: String { rawValue }
    public var icon: String {
        switch self {
        case .arrow: return "arrow.up.right"
        case .rect: return "rectangle"
        case .pen: return "pencil.tip"
        case .highlighter: return "highlighter"
        case .blur: return "eye.slash"
        }
    }
}

public struct AnnotationStroke: Identifiable {
    public let id = UUID()
    public let tool: AnnotationTool
    public let color: NSColor
    public let lineWidth: CGFloat
    public var points: [CGPoint]
}

public struct ScreenshotAnnotationView: View {
    public let image: NSImage
    public let onCopy: ([AnnotationStroke]) -> Void
    public let onSave: ([AnnotationStroke]) -> Void
    public let onClose: () -> Void

    @State private var selectedTool: AnnotationTool = .arrow
    @State private var selectedColor: NSColor = .systemRed
    @State private var strokes: [AnnotationStroke] = []
    @State private var activeStroke: AnnotationStroke?

    private let palette: [NSColor] = [.systemRed, .systemBlue, .systemYellow, .systemGreen, .white]

    public init(
        image: NSImage,
        onCopy: @escaping ([AnnotationStroke]) -> Void,
        onSave: @escaping ([AnnotationStroke]) -> Void,
        onClose: @escaping () -> Void
    ) {
        self.image = image
        self.onCopy = onCopy
        self.onSave = onSave
        self.onClose = onClose
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Toolbar
            HStack(spacing: 8) {
                ForEach(AnnotationTool.allCases) { tool in
                    Button(action: { selectedTool = tool }) {
                        Image(systemName: tool.icon)
                            .font(.system(size: FS.body, weight: .semibold))
                            .frame(width: 28, height: 24)
                            .background(RoundedRectangle(cornerRadius: 5).fill(selectedTool == tool ? Tone.accent : Color.primary.opacity(0.08)))
                            .foregroundColor(selectedTool == tool ? .white : .primary)
                    }
                    .buttonStyle(.plain)
                }

                Divider().frame(height: 18)

                ForEach(palette, id: \.self) { color in
                    Circle()
                        .fill(Color(nsColor: color))
                        .frame(width: 16, height: 16)
                        .overlay(Circle().stroke(selectedColor == color ? Color.white : Color.clear, lineWidth: 2))
                        .onTapGesture { selectedColor = color }
                }

                Spacer()

                Button(tr("Hoàn tác", "Undo")) {
                    if !strokes.isEmpty { strokes.removeLast() }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(strokes.isEmpty)

                Button(tr("Lưu", "Save")) { onSave(strokes) }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                Button(tr("Copy", "Copy")) { onCopy(strokes) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)

                Button(action: onClose) {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(10)
            .background(Color(nsColor: .windowBackgroundColor))

            Divider()

            // Canvas
            GeometryReader { geo in
                ZStack {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: geo.size.width, height: geo.size.height)

                    Canvas { ctx, size in
                        let all = strokes + (activeStroke.map { [$0] } ?? [])
                        for stroke in all {
                            draw(stroke: stroke, in: &ctx, canvasSize: size)
                        }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                let nx = value.location.x / max(1, geo.size.width)
                                let ny = value.location.y / max(1, geo.size.height)
                                let pt = CGPoint(x: nx, y: ny)
                                if activeStroke == nil {
                                    activeStroke = AnnotationStroke(
                                        tool: selectedTool,
                                        color: selectedColor,
                                        lineWidth: selectedTool == .highlighter ? 14 : 3,
                                        points: [pt]
                                    )
                                } else if selectedTool == .pen || selectedTool == .highlighter {
                                    activeStroke?.points.append(pt)
                                } else {
                                    if activeStroke?.points.count == 1 {
                                        activeStroke?.points.append(pt)
                                    } else {
                                        activeStroke?.points[1] = pt
                                    }
                                }
                            }
                            .onEnded { _ in
                                if let s = activeStroke {
                                    strokes.append(s)
                                    activeStroke = nil
                                }
                            }
                    )
                }
            }
        }
        .frame(minWidth: 560, minHeight: 400)
    }

    private func draw(stroke: AnnotationStroke, in ctx: inout GraphicsContext, canvasSize: CGSize) {
        guard let first = stroke.points.first else { return }
        let p1 = CGPoint(x: first.x * canvasSize.width, y: first.y * canvasSize.height)
        let lastPt = stroke.points.last ?? first
        let p2 = CGPoint(x: lastPt.x * canvasSize.width, y: lastPt.y * canvasSize.height)
        let color = Color(nsColor: stroke.color)

        switch stroke.tool {
        case .pen, .highlighter:
            var path = Path()
            path.move(to: p1)
            for pt in stroke.points.dropFirst() {
                path.addLine(to: CGPoint(x: pt.x * canvasSize.width, y: pt.y * canvasSize.height))
            }
            ctx.stroke(path, with: .color(stroke.tool == .highlighter ? color.opacity(0.38) : color), style: StrokeStyle(lineWidth: stroke.lineWidth, lineCap: .round, lineJoin: .round))
        case .rect:
            let rect = CGRect(x: min(p1.x, p2.x), y: min(p1.y, p2.y), width: abs(p2.x - p1.x), height: abs(p2.y - p1.y))
            ctx.stroke(Path(rect), with: .color(color), lineWidth: stroke.lineWidth)
        case .blur:
            let rect = CGRect(x: min(p1.x, p2.x), y: min(p1.y, p2.y), width: abs(p2.x - p1.x), height: abs(p2.y - p1.y))
            ctx.fill(Path(rect), with: .color(Color.black.opacity(0.85)))
        case .arrow:
            var path = Path()
            path.move(to: p1)
            path.addLine(to: p2)
            let angle = atan2(p2.y - p1.y, p2.x - p1.x)
            let headLen: CGFloat = 14
            path.move(to: p2)
            path.addLine(to: CGPoint(x: p2.x - headLen * cos(angle - .pi / 6), y: p2.y - headLen * sin(angle - .pi / 6)))
            path.move(to: p2)
            path.addLine(to: CGPoint(x: p2.x - headLen * cos(angle + .pi / 6), y: p2.y - headLen * sin(angle + .pi / 6)))
            ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: stroke.lineWidth, lineCap: .round, lineJoin: .round))
        }
    }
}
