import Foundation

/// Shared by drawing and hit testing. The source unit is mm for checks and pt for envelopes.
struct PreviewGeometry {
    let scale: CGFloat
    let paper: CGRect

    init?(profile: Profile, size: CGSize) {
        guard profile.validGeometry else { return nil }
        self.init(source: CGSize(width: profile.width, height: profile.height), size: size, inset: 1)
    }

    init?(source: CGSize, size: CGSize, inset: CGFloat = 0) {
        guard source.width > 0, source.height > 0 else { return nil }
        let k = min((size.width - inset * 2) / source.width, (size.height - inset * 2) / source.height)
        guard k.isFinite, k > 0 else { return nil }
        scale = k
        let w = source.width * k
        let h = source.height * k
        paper = CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
    }

    func screenRect(_ rect: CGRect) -> CGRect {
        CGRect(
            x: paper.minX + rect.minX * scale, y: paper.minY + rect.minY * scale,
            width: rect.width * scale, height: rect.height * scale)
    }

    func frame(for slot: Slot, editing: Bool = false) -> CGRect {
        let height = slot.size / Document.mm * scale
        let width = slot.width * scale
        let minWidth: CGFloat = editing ? (slot.field == .amount ? 116 : 140) : 32
        let w = min(paper.width, max(width + 6, minWidth))
        let h = min(paper.height, max(height + 5, editing ? 28 : 22))
        let left = paper.minX + slot.x * scale - 3
        let top = paper.minY + slot.y * scale + (height - h) / 2
        return CGRect(
            x: min(max(paper.minX, left), paper.maxX - w),
            y: min(max(paper.minY, top), paper.maxY - h), width: w, height: h)
    }
}
