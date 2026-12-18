import SwiftUI
import AppKit

public enum AnnotationTool: String, CaseIterable, Identifiable, Sendable {
    case arrow
    case rect
    case ellipse
    case pen
    case highlighter
    case text
    case blur

    public var id: String { rawValue }
    public var icon: String {
        switch self {
        case .arrow: return "arrow.up.right"
        case .rect: return "rectangle"
        case .ellipse: return "circle"
        case .pen: return "pencil.tip"
        case .highlighter: return "highlighter"
        case .text: return "textformat"
        case .blur: return "checkerboard.rectangle"
        }
    }

    @MainActor
    public var tooltip: String {
        switch self {
        case .arrow: return tr("Mũi tên", "Arrow")
        case .rect: return tr("Khung chữ nhật", "Rectangle")
        case .ellipse: return tr("Hình tròn / Elip", "Ellipse")
        case .pen: return tr("Bút vẽ tự do", "Freehand Pen")
        case .highlighter: return tr("Bút dạ quang", "Highlighter")
        case .text: return tr("Chữ chú thích", "Text Note")
        case .blur: return tr("Che mờ / Khảm Mosaic", "Blur / Pixelate")
        }
    }
}

public struct AnnotationStroke: Identifiable {
    public let id = UUID()
    public let tool: AnnotationTool
    public let color: NSColor
    public let lineWidth: CGFloat
    public var points: [CGPoint]
    public var text: String?

    public init(tool: AnnotationTool, color: NSColor, lineWidth: CGFloat, points: [CGPoint], text: String? = nil) {
        self.tool = tool
        self.color = color
        self.lineWidth = lineWidth
        self.points = points
        self.text = text
    }
}

public struct ScreenshotAnnotationView: View {
    public let image: NSImage
    public let onCopy: ([AnnotationStroke]) -> Void
    public let onSave: ([AnnotationStroke]) -> Void
    public let onPin: (([AnnotationStroke]) -> Void)?
    public let onClose: () -> Void

    @State private var selectedTool: AnnotationTool = .arrow
    @State private var selectedColor: NSColor = .systemRed
    @State private var strokeThickness: CGFloat = 3.5
    @State private var strokes: [AnnotationStroke] = []
    @State private var redoStack: [AnnotationStroke] = []
    @State private var activeStroke: AnnotationStroke?
    @State private var pendingTextPoint: CGPoint?
    @State private var pendingTextInput: String = ""

    private let palette: [NSColor] = [.systemRed, .systemOrange, .systemYellow, .systemGreen, .systemBlue, .white, .black]

    public init(
        image: NSImage,
        onCopy: @escaping ([AnnotationStroke]) -> Void,
        onSave: @escaping ([AnnotationStroke]) -> Void,
        onPin: (([AnnotationStroke]) -> Void)? = nil,
        onClose: @escaping () -> Void
    ) {
        self.image = image
        self.onCopy = onCopy
        self.onSave = onSave
        self.onPin = onPin
        self.onClose = onClose
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Toolbar
            HStack(spacing: 5) {
                ForEach(AnnotationTool.allCases) { tool in
                    Button(action: { selectedTool = tool }) {
                        Image(systemName: tool.icon)
                            .font(.system(size: FS.body, weight: .semibold))
                            .frame(width: 26, height: 24)
                            .background(RoundedRectangle(cornerRadius: 5).fill(selectedTool == tool ? Tone.accent : Color.primary.opacity(0.08)))
                            .foregroundColor(selectedTool == tool ? .white : .primary)
                    }
                    .buttonStyle(.plain)
                    .help(tool.tooltip)
                }

                Divider().frame(height: 18)

                ForEach(palette, id: \.self) { color in
                    Circle()
                        .fill(Color(nsColor: color))
                        .frame(width: 15, height: 15)
                        .overlay(Circle().stroke(selectedColor == color ? Tone.accent : Color.primary.opacity(0.25), lineWidth: selectedColor == color ? 2 : 0.8))
                        .onTapGesture { selectedColor = color }
                }

                Divider().frame(height: 18)

                // Thickness presets
                HStack(spacing: 4) {
                    ForEach([CGFloat(2.0), CGFloat(3.5), CGFloat(6.5)], id: \.self) { w in
                        Button(action: { strokeThickness = w }) {
                            Circle()
                                .fill(strokeThickness == w ? Tone.accent : Color.secondary)
                                .frame(width: w + 3, height: w + 3)
                                .frame(width: 16, height: 16)
                        }
                        .buttonStyle(.plain)
                    }
                }

                Spacer()

                Button(action: {
                    if let last = strokes.popLast() { redoStack.append(last) }
                }) {
                    Image(systemName: "arrow.uturn.backward")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(strokes.isEmpty)
                .help(tr("Hoàn tác", "Undo"))

                Button(action: {
                    if let item = redoStack.popLast() { strokes.append(item) }
                }) {
                    Image(systemName: "arrow.uturn.forward")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(redoStack.isEmpty)
                .help(tr("Làm lại", "Redo"))

                if let onPin {
                    Button(action: { onPin(strokes) }) {
                        Label(tr("Ghim", "Pin"), systemImage: "pin.fill")
                            .font(.system(size: FS.caption, weight: .semibold))
                            .fixedSize()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .fixedSize()
                    .help(tr("Ghim ảnh nổi trên màn hình", "Pin floating on screen"))
                }

                Button(action: { onSave(strokes) }) {
                    Label(tr("Lưu", "Save"), systemImage: "square.and.arrow.down")
                        .font(.system(size: FS.caption, weight: .semibold))
                        .fixedSize()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .fixedSize()
                .help(tr("Lưu ảnh PNG vào thư mục Downloads", "Save PNG to Downloads"))

                Button(action: { onCopy(strokes) }) {
                    Label(tr("Chép", "Copy"), systemImage: "doc.on.doc")
                        .font(.system(size: FS.caption, weight: .semibold))
                        .fixedSize()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .fixedSize()
                .help(tr("Chép ảnh vào Clipboard", "Copy to Clipboard"))

                Button(action: onClose) {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .fixedSize()
                .help(tr("Đóng cửa sổ chú thích", "Close"))
            }
            .padding(10)
            .background(Color(nsColor: .windowBackgroundColor))

            if pendingTextPoint != nil {
                HStack(spacing: 6) {
                    Text(tr("Chữ chú thích:", "Annotation text:"))
                        .font(.system(size: FS.caption, weight: .semibold))
                    TextField(tr("Nhập nội dung rồi bấm Enter...", "Type note and press Enter..."), text: $pendingTextInput)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { commitPendingText() }
                    Button(tr("Thêm", "Add")) { commitPendingText() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    Button(tr("Huỷ", "Cancel")) {
                        pendingTextPoint = nil
                        pendingTextInput = ""
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Tone.accent.opacity(0.08))
            }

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
                                let nx = max(0, min(1, value.location.x / max(1, geo.size.width)))
                                let ny = max(0, min(1, value.location.y / max(1, geo.size.height)))
                                let pt = CGPoint(x: nx, y: ny)
                                if selectedTool == .text {
                                    pendingTextPoint = pt
                                    return
                                }
                                if activeStroke == nil {
                                    activeStroke = AnnotationStroke(
                                        tool: selectedTool,
                                        color: selectedColor,
                                        lineWidth: selectedTool == .highlighter ? strokeThickness * 4.2 : strokeThickness,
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
                                if selectedTool == .text { return }
                                if let s = activeStroke {
                                    strokes.append(s)
                                    redoStack.removeAll()
                                    activeStroke = nil
                                }
                            }
                    )
                }
            }
        }
        .frame(minWidth: 840, minHeight: 480)
    }

    private func commitPendingText() {
        guard let pt = pendingTextPoint else { return }
        let trimmed = pendingTextInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            strokes.append(AnnotationStroke(
                tool: .text,
                color: selectedColor,
                lineWidth: strokeThickness,
                points: [pt],
                text: trimmed
            ))
            redoStack.removeAll()
        }
        pendingTextPoint = nil
        pendingTextInput = ""
    }

    private func draw(stroke: AnnotationStroke, in ctx: inout GraphicsContext, canvasSize: CGSize) {
        guard let first = stroke.points.first else { return }
        let p1 = CGPoint(x: first.x * canvasSize.width, y: first.y * canvasSize.height)
        let last = stroke.points.last ?? first
        let p2 = CGPoint(x: last.x * canvasSize.width, y: last.y * canvasSize.height)
        let swiftColor = Color(nsColor: stroke.color)

        switch stroke.tool {
        case .pen, .highlighter:
            var path = Path()
            path.move(to: p1)
            for pt in stroke.points.dropFirst() {
                path.addLine(to: CGPoint(x: pt.x * canvasSize.width, y: pt.y * canvasSize.height))
            }
            ctx.stroke(
                path,
                with: .color(stroke.tool == .highlighter ? swiftColor.opacity(0.38) : swiftColor),
                style: StrokeStyle(lineWidth: stroke.lineWidth, lineCap: .round, lineJoin: .round)
            )
        case .rect:
            let rect = CGRect(x: min(p1.x, p2.x), y: min(p1.y, p2.y), width: abs(p2.x - p1.x), height: abs(p2.y - p1.y))
            ctx.stroke(Path(rect), with: .color(swiftColor), lineWidth: stroke.lineWidth)
        case .ellipse:
            let rect = CGRect(x: min(p1.x, p2.x), y: min(p1.y, p2.y), width: abs(p2.x - p1.x), height: abs(p2.y - p1.y))
            ctx.stroke(Path(ellipseIn: rect), with: .color(swiftColor), lineWidth: stroke.lineWidth)
        case .blur:
            let rect = CGRect(x: min(p1.x, p2.x), y: min(p1.y, p2.y), width: abs(p2.x - p1.x), height: abs(p2.y - p1.y))
            let cell: CGFloat = 8
            ctx.fill(Path(rect), with: .color(Color.black.opacity(0.45)))
            var y = rect.minY
            var row = 0
            while y < rect.maxY {
                var x = rect.minX
                var col = 0
                while x < rect.maxX {
                    let shade: Double = ((row + col) % 2 == 0) ? 0.28 : 0.14
                    let tile = CGRect(x: x, y: y, width: min(cell, rect.maxX - x), height: min(cell, rect.maxY - y))
                    ctx.fill(Path(tile), with: .color(Color.white.opacity(shade)))
                    x += cell
                    col += 1
                }
                y += cell
                row += 1
            }
            ctx.stroke(Path(rect), with: .color(Color.white.opacity(0.45)), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
        case .text:
            if let text = stroke.text, !text.isEmpty {
                let fontSize = max(14, stroke.lineWidth * 5.0)
                let shadow = Text(text).font(.system(size: fontSize, weight: .bold)).foregroundColor(.black.opacity(0.75))
                let fg = Text(text).font(.system(size: fontSize, weight: .bold)).foregroundColor(swiftColor)
                ctx.draw(shadow, at: CGPoint(x: p1.x + 1.5, y: p1.y + 1.5), anchor: .topLeading)
                ctx.draw(fg, at: p1, anchor: .topLeading)
            }
        case .arrow:
            var path = Path()
            path.move(to: p1)
            path.addLine(to: p2)
            let angle = atan2(p2.y - p1.y, p2.x - p1.x)
            let headLen: CGFloat = max(12, stroke.lineWidth * 3.8)
            let a1 = CGPoint(x: p2.x - headLen * cos(angle - .pi / 6), y: p2.y - headLen * sin(angle - .pi / 6))
            let a2 = CGPoint(x: p2.x - headLen * cos(angle + .pi / 6), y: p2.y - headLen * sin(angle + .pi / 6))
            path.move(to: p2); path.addLine(to: a1)
            path.move(to: p2); path.addLine(to: a2)
            ctx.stroke(path, with: .color(swiftColor), style: StrokeStyle(lineWidth: stroke.lineWidth, lineCap: .round, lineJoin: .round))
        }
    }
}
