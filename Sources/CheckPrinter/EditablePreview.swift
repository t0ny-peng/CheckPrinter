import SwiftUI

/// Map the check's physical coordinates to the centered on-screen preview.
/// Print compensation is applied only when creating the PDF.
struct PreviewGeometry {
    let scale: CGFloat
    let paper: CGRect

    init?(profile: Profile, size: CGSize) {
        guard profile.validGeometry, size.width > 2, size.height > 2 else { return nil }
        let k = min((size.width - 2) / profile.width, (size.height - 2) / profile.height)
        scale = k
        let w = profile.width * k
        let h = profile.height * k
        paper = CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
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

struct EditablePreview: View {
    @Binding var check: Check
    let profile: Profile
    let l: Language
    let guides: Bool
    @State private var editing: Field?
    @State private var hover: Field?
    @State private var calendar = false
    @FocusState private var focus: Field?

    var body: some View {
        GeometryReader { proxy in
            if let geometry = PreviewGeometry(profile: profile, size: proxy.size) {
                ZStack(alignment: .topLeading) {
                    CheckPreview(check: check, profile: profile, l: l, guides: guides, hiddenField: editing)
                        .contentShape(Rectangle())
                        .onTapGesture { finish() }
                    ForEach(profile.slots) { slot in
                        if editing != slot.field {
                            let rect = geometry.frame(for: slot)
                            target(slot.field)
                                .frame(width: rect.width, height: rect.height)
                                .position(x: rect.midX, y: rect.midY)
                        }
                    }
                    if let editing, let slot = profile.slots.first(where: { $0.field == editing }) {
                        let rect = geometry.frame(for: slot, editing: true)
                        editor(slot, scale: geometry.scale)
                            .frame(width: rect.width, height: rect.height)
                            .background(Color.white)
                            .overlay(
                                RoundedRectangle(cornerRadius: 3).strokeBorder(Color.cobalt, lineWidth: 1.4)
                                    .allowsHitTesting(false)
                            )
                            .position(x: rect.midX, y: rect.midY)
                            .id(editing)
                    }
                }
            }
        }
        .onChange(of: focus) { old, new in
            if let old, old == editing && new == nil { editing = nil }
        }
        .onChange(of: profile.id) { finish() }
    }

    private func finish() {
        editing = nil
        focus = nil
        hover = nil
        calendar = false
    }

    @ViewBuilder private func target(_ field: Field) -> some View {
        let label =
            field == .words
            ? l("修改数字金额，自动更新英文拼写", "Edit the amount to update its wording")
            : l("编辑", "Edit ") + field.title(l)
        let button = Button {
            hover = nil
            if field == .date {
                editing = nil
                focus = nil
                calendar = true
            } else {
                // Always derive the written amount from the numeric value.
                editing = field == .words ? .amount : field
            }
        } label: {
            RoundedRectangle(cornerRadius: 3)
                .fill(Color.cobalt.opacity(hover == field ? 0.065 : 0))
                .overlay(
                    RoundedRectangle(cornerRadius: 3).strokeBorder(Color.cobalt.opacity(hover == field ? 0.65 : 0))
                )
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(label).accessibilityValue(check.text(field))
            .help(label)
            .onHover { inside in
                if inside { hover = field } else if hover == field { hover = nil }
            }
        if field == .date {
            button.popover(isPresented: $calendar) {
                VStack(spacing: 8) {
                    DatePicker(l("日期", "Date"), selection: $check.date, displayedComponents: .date)
                        .datePickerStyle(.graphical).labelsHidden()
                    HStack {
                        Button(l("今天", "Today")) { check.date = Date() }
                        Spacer()
                        Text(check.dateText).monospacedDigit()
                        Button(l("完成", "Done")) { calendar = false }.keyboardShortcut(.defaultAction)
                    }
                }.padding(12).frame(width: 286)
            }
        } else {
            button
        }
    }

    private func editor(_ slot: Slot, scale: CGFloat) -> some View {
        let field = slot.field
        let binding = field == .amount ? $check.amount : field == .payee ? $check.payee : $check.memo
        let size = min(20, max(13, slot.size * scale / Document.mm))
        return TextField(field.title(l), text: binding)
            .textFieldStyle(.plain)
            .font(.custom(field == .amount ? "Menlo" : "Helvetica", fixedSize: size))
            .padding(.horizontal, 4)
            .focused($focus, equals: field)
            .task(id: field) {
                // Wait until the newly mounted native text field can become first responder.
                await Task.yield()
                guard !Task.isCancelled, editing == field else { return }
                focus = field
            }
            .onSubmit { finish() }
            .onExitCommand { finish() }
            .accessibilityLabel(l("票面", "Preview ") + field.title(l))
    }
}
