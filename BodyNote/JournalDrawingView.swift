import SwiftUI
import PencilKit
import BodyNoteCore

struct JournalDrawingView: View {
    let draftID: UUID
    let initialTemplate: JournalDrawingTemplate
    let onTemplateChange: (JournalDrawingTemplate) throws -> Void
    let onAttach: (Data) throws -> Void
    @EnvironmentObject private var store: JournalStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @StateObject private var sketch = JournalSketch()
    @State private var tool = SketchTool.pen
    @State private var templateError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if sketch.ready {
                HStack {
                    Text("그리기 템플릿").accessibilityHidden(true)
                    Spacer(minLength: 8)
                    Menu {
                        templateButton(.blank)
                        Section("필드하키 보드") {
                            ForEach(JournalDrawingTemplate.allCases.filter { $0 != .blank }) { option in
                                templateButton(option)
                            }
                        }
                    } label: {
                        HStack {
                            VStack(alignment: .trailing, spacing: 1) {
                                Text(sketch.template.title)
                                if sketch.template == .hockeyQuarter {
                                    Text("슈팅 서클 · 골대").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Image(systemName: "chevron.up.chevron.down").font(.caption)
                        }
                        .frame(minHeight: 44)
                    }
                    .accessibilityLabel("그리기 템플릿")
                    .accessibilityValue(sketch.template.title)
                    .accessibilityIdentifier("journal.drawing.template")
                    .disabled(sketch.attached)
                }
                Picker("그리기 도구", selection: $tool) {
                    ForEach(SketchTool.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .disabled(sketch.attached)
                SketchPaper(canvas: sketch.canvas, tool: tool, artwork: sketch.artwork)
                    .aspectRatio(JournalSketch.page.width / JournalSketch.page.height, contentMode: .fit)
                    .overlay { Rectangle().strokeBorder(.secondary.opacity(0.35)).allowsHitTesting(false) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(!sketch.attached)
            } else if sketch.problem == nil {
                ProgressView("그림 여는 중")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if let problem = sketch.problem {
                Text(problem).font(.footnote).foregroundStyle(.red)
                Button("다시 시도") {
                    if sketch.ready { sketch.saveChanges() }
                    else { loadSketch() }
                }
            }
        }
        .padding()
        .navigationTitle("그림 그리기")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("닫기") {
                    if sketch.saveChanges() { dismiss() }
                }
                .accessibilityIdentifier("journal.drawing.close")
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(sketch.attached ? "완료" : "일지에 첨부") {
                    if sketch.attach(using: onAttach) { dismiss() }
                }
                .disabled(!sketch.canAttach)
                .accessibilityIdentifier("journal.drawing.attach")
            }
        }
        .interactiveDismissDisabled(sketch.ready && sketch.problem != nil)
        .onAppear(perform: loadSketch)
        .onChange(of: phase) { _, phase in
            if phase != .active { sketch.saveChanges() }
        }
        .onDisappear { sketch.saveChanges() }
        .saveError($templateError)
    }

    private func templateButton(_ option: JournalDrawingTemplate) -> some View {
        Button {
            do { try sketch.selectTemplate(option, saving: onTemplateChange) }
            catch { templateError = error.localizedDescription }
        } label: {
            if sketch.template == option {
                Label(option.title, systemImage: "checkmark")
            } else {
                Text(option.title)
            }
        }
        .accessibilityIdentifier("journal.drawing.template.\(option.rawValue)")
    }

    private func loadSketch() {
        sketch.load(from: store.media, draftID: draftID, template: initialTemplate)
    }
}

private enum SketchTool: String, CaseIterable {
    case pen = "펜", marker = "형광펜", eraser = "지우개"

    var pencilTool: any PKTool {
        switch self {
        case .pen: return PKInkingTool(.pen, color: .black, width: 4)
        case .marker: return PKInkingTool(.marker, color: .systemOrange, width: 14)
        case .eraser: return PKEraserTool(.vector)
        }
    }
}

@MainActor
private final class JournalSketch: NSObject, ObservableObject, PKCanvasViewDelegate {
    // Stroke coordinates and the exported page stay the same during rotation and Split View.
    static let page = CGRect(x: 0, y: 0, width: 1024, height: 768)
    let canvas = PKCanvasView(frame: JournalSketch.page)
    @Published private(set) var ready = false
    @Published private(set) var hasInk = false
    @Published private(set) var attached = false
    @Published private(set) var problem: String?
    @Published private(set) var template = JournalDrawingTemplate.blank
    private(set) var artwork: UIImage?
    var canAttach: Bool { ready && (hasInk || template != .blank) }
    private var media: JournalAttachmentStore?
    private var draftID: UUID?
    private var savedData: Data?
    private let autosave = DraftAutosave()

    func load(from media: JournalAttachmentStore, draftID: UUID, template: JournalDrawingTemplate) {
        guard !ready else { return }
        do {
            let data = try media.drawingDraft(for: draftID)
            let image = try Self.artwork(for: template)
            canvas.drawing = try data.map { try PKDrawing(data: $0) } ?? PKDrawing()
            self.media = media
            self.draftID = draftID
            self.artwork = image
            self.template = template
            savedData = data
            hasInk = !canvas.drawing.bounds.isEmpty
            canvas.delegate = self
            ready = true
            problem = nil
        } catch {
            problem = "그림을 열지 못했어요. \(error.localizedDescription)"
        }
    }

    func selectTemplate(_ option: JournalDrawingTemplate, saving persist: (JournalDrawingTemplate) throws -> Void) throws {
        guard ready, !attached, template != option else { return }
        let image = try Self.artwork(for: option)
        try persist(option)
        artwork = image
        template = option
    }

    private static func artwork(for template: JournalDrawingTemplate) throws -> UIImage? {
        guard let name = template.artworkName else { return nil }
        guard let image = UIImage(named: name) else {
            throw CocoaError(.fileReadNoSuchFile, userInfo: [NSLocalizedDescriptionKey: "\(template.title) 배경을 열지 못했어요."])
        }
        return image
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        hasInk = !canvasView.drawing.bounds.isEmpty
        autosave.schedule { [weak self] in self?.saveChanges() }
    }

    @discardableResult
    func saveChanges() -> Bool {
        autosave.cancel()
        guard ready, let media, let draftID else { return true }
        let drawing = canvas.drawing
        let data = attached || drawing.bounds.isEmpty ? nil : drawing.dataRepresentation()
        do {
            if data != savedData {
                try media.saveDrawingDraft(data, for: draftID)
                savedData = data
            }
            problem = nil
            return true
        } catch {
            problem = "그림을 보관하지 못했어요. \(error.localizedDescription)"
            return false
        }
    }

    func attach(using onAttach: (Data) throws -> Void) -> Bool {
        let drawing = canvas.drawing
        guard ready, !drawing.bounds.isEmpty || template != .blank else { return false }
        if !attached {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 2
            format.opaque = true
            let page = Self.page
            let ink = drawing.bounds.isEmpty ? nil : drawing.image(from: page, scale: format.scale)
            let image = UIGraphicsImageRenderer(bounds: page, format: format).pngData { context in
                context.cgContext.setFillColor(UIColor.white.cgColor)
                context.cgContext.fill(page)
                artwork?.draw(in: page)
                ink?.draw(in: page)
            }
            do {
                try onAttach(image)
                attached = true
            } catch {
                problem = "일지에 그림을 첨부하지 못했어요. \(error.localizedDescription)"
                return false
            }
        }
        return saveChanges()
    }
}

private struct SketchPaper: UIViewRepresentable {
    let canvas: PKCanvasView
    let tool: SketchTool
    let artwork: UIImage?

    func makeUIView(context: Context) -> PaperView {
        let paper = PaperView(frame: .zero)
        canvas.contentSize = JournalSketch.page.size
        canvas.contentInsetAdjustmentBehavior = .never
        canvas.isScrollEnabled = false
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.overrideUserInterfaceStyle = .light
        canvas.drawingPolicy = .anyInput
        canvas.isAccessibilityElement = true
        canvas.accessibilityLabel = "그림 종이"
        canvas.accessibilityIdentifier = "journal.drawing.canvas"
        canvas.accessibilityTraits.insert(.allowsDirectInteraction)
        // Scale the page as a unit so strokes stay aligned with the board during rotation.
        paper.sheet.backgroundColor = .white
        paper.sheet.contentMode = .scaleToFill
        paper.sheet.isUserInteractionEnabled = true
        paper.sheet.isAccessibilityElement = false
        paper.sheet.addSubview(canvas)
        paper.addSubview(paper.sheet)
        return paper
    }

    func updateUIView(_ paper: PaperView, context: Context) {
        if paper.sheet.image !== artwork { paper.sheet.image = artwork }
        if paper.selectedTool != tool {
            paper.selectedTool = tool
            canvas.tool = tool.pencilTool
        }
    }

    final class PaperView: UIView {
        let sheet = UIImageView(frame: JournalSketch.page)
        var selectedTool: SketchTool?

        override func layoutSubviews() {
            super.layoutSubviews()
            guard bounds.width > 0, bounds.height > 0 else { return }
            let page = JournalSketch.page
            let scale = min(bounds.width / page.width, bounds.height / page.height)
            sheet.transform = CGAffineTransform(scaleX: scale, y: scale)
            sheet.center = CGPoint(x: bounds.midX, y: bounds.midY)
        }
    }
}
