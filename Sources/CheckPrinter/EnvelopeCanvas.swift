import SwiftUI

/// Editing handles are kept out of the shared confirmation preview and PDF.
struct EnvelopeCanvas: View {
    @Binding var envelope: Envelope
    let page: Envelope.Layout
    let l: Language
    let guides: Bool
    let selected: Envelope.Block?
    let select: (Envelope.Block) -> Void
    let remove: (UUID) -> Void
    let savePositions: () -> Void

    private struct Drag {
        let block: Envelope.Block
        let frame: CGRect
        let scale: CGFloat
        let resize: Bool
    }
    @State private var drag: Drag?
    @State private var hoveredBox: UUID?
    @Namespace private var surface

    var body: some View {
        GeometryReader { proxy in
            let geometry = PreviewGeometry(source: Envelope.size, size: proxy.size)
            ZStack(alignment: .topLeading) {
                EnvelopePreview(page: page, l: l, guides: guides)
                if guides, let geometry {
                    ForEach(page.all, id: \.block) { field in
                        let frame = geometry.screenRect(field.guideBounds)
                        let active = (drag?.block ?? selected) == field.block
                        handles(field, frame: frame, active: active, scale: geometry.scale)
                            .position(x: frame.midX, y: frame.midY)
                            .zIndex(active ? 1 : 0)
                    }
                    if drag == nil, let id = hoveredBox,
                        let field = page.boxes.first(where: { $0.block == .text(id) })
                    {
                        let corner = geometry.screenRect(field.guideBounds).origin
                        deleteButton(id, name: field.name)
                            .position(corner)
                            .zIndex(2)
                    }
                }
            }
            .contentShape(Rectangle())
            .coordinateSpace(name: surface)
            .onContinuousHover(coordinateSpace: .local) { phase in
                guard guides, drag == nil, let geometry, case .active(let point) = phase else {
                    hoveredBox = nil
                    return
                }
                let next = geometry.deleteTarget(at: point, boxes: page.boxes, selected: selected)
                if next != hoveredBox { hoveredBox = next }
            }
            .onChange(of: guides) { hoveredBox = nil }
        }
    }

    private func deleteButton(_ id: UUID, name: String) -> some View {
        Button {
            hoveredBox = nil
            remove(id)
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(Color.signal, in: Circle())
                .overlay(Circle().strokeBorder(.white, lineWidth: 1.5))
                .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(l("删除", "Delete ") + name)
        .accessibilityLabel(l("删除", "Delete ") + name)
    }

    private func handles(_ field: Envelope.Address, frame: CGRect, active: Bool, scale: CGFloat) -> some View {
        ZStack(alignment: .bottomTrailing) {
            Rectangle()
                .fill(Color.cobalt.opacity(active ? 0.045 : 0))
                .frame(width: frame.width, height: frame.height)
                .overlay {
                    if active { Rectangle().strokeBorder(Color.cobalt, lineWidth: 1.5) }
                }
                .contentShape(Rectangle())
                .gesture(gesture(field, scale: scale, resize: false))
                .onTapGesture { select(field.block) }
                .accessibilityLabel(field.name)
                .help(l("拖动以移动，点击编辑", "Drag to move, click to edit"))
            if field.block.isText {
                Image(systemName: "arrow.down.right.and.arrow.up.left")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(active ? Color.white : .navy)
                    .frame(width: 16, height: 16)
                    .background(active ? Color.cobalt : .stripe)
                    .contentShape(Rectangle())
                    .gesture(gesture(field, scale: scale, resize: true))
                    .help(l("拖动调整文本框大小", "Drag to resize the text box"))
                    .offset(x: 6, y: 6)
            }
        }
    }

    private func gesture(_ field: Envelope.Address, scale: CGFloat, resize: Bool) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .named(surface))
            .onChanged { value in
                if drag == nil {
                    hoveredBox = nil
                    drag = Drag(block: field.block, frame: field.bounds, scale: scale, resize: resize)
                    select(field.block)
                }
                guard let drag, drag.block == field.block else { return }
                envelope.drag(
                    drag.block, from: drag.frame, by: value.translation, scale: drag.scale, resize: drag.resize)
            }
            .onEnded { _ in
                drag = nil
                if !field.block.isText { savePositions() }
            }
    }
}

extension PreviewGeometry {
    /// Use screen points so the hover radius stays the same across window sizes.
    func deleteTarget(at point: CGPoint, boxes: [Envelope.Address], selected: Envelope.Block?) -> UUID? {
        var closest: UUID?
        var distance: CGFloat = 18
        for field in boxes {
            guard case .text(let id) = field.block else { continue }
            let corner = screenRect(field.guideBounds).origin
            let d = hypot(point.x - corner.x, point.y - corner.y)
            if d < distance || (d == distance && field.block == selected) {
                closest = id
                distance = d
            }
        }
        return closest
    }
}
