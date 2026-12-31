import SwiftUI

struct Templates: View {
    @ObservedObject var w: Workspace
    let close: () -> Void
    @State private var draft = Profile.boa
    @State private var remove = false
    @State private var highlight: Field? = nil
    @State private var pending: Profile?
    @State private var invalid = Set<String>()
    @State private var fieldRevision = 0
    var l: Language { w.lang }
    var stored: Profile? { w.settings.all.first { $0.id == draft.id } }
    var changed: Bool { draft != stored || !invalid.isEmpty }
    var error: String? {
        if !invalid.isEmpty { return l("请检查红色输入框", "Check the red fields") }
        if w.settings.all.contains(where: {
            $0.id != draft.id && $0.name == draft.name.trimmingCharacters(in: .whitespaces)
        }) {
            return l("模板名称已存在", "This name is already in use")
        }
        return draft.issue(l)
    }
    func open(_ p: Profile) {
        if changed { pending = p } else { load(p) }
    }
    func load(_ p: Profile) {
        draft = p
        invalid.removeAll()
        highlight = nil
    }
    func save() {
        draft.name = draft.name.trimmingCharacters(in: .whitespaces)
        w.settings.saveTemplate(draft)
        close()
    }
    var body: some View {
        HStack(spacing: 8) {
            VStack(spacing: 0) {
                Label(l("支票模板", "Check templates"), systemImage: "rectangle.stack").panelHeading()
                HStack {
                    Button {
                        open(.blank(l("新模板", "New template")))
                    } label: {
                        Label(l("新增", "New"), systemImage: "plus")
                    }
                    Button {
                        open(draft.duplicate(named: draft.name + l(" 副本", " copy")))
                    } label: {
                        Label(l("复制", "Copy"), systemImage: "square.on.square")
                    }
                    Spacer()
                    Button {
                        remove = true
                    } label: {
                        Image(systemName: "trash")
                    }.disabled(draft.builtIn || stored == nil)
                }.bar()
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(w.settings.all + (stored == nil ? [draft] : [])) { item in
                            Button {
                                if draft.id != item.id { open(item) }
                            } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(item.name).bold().lineLimit(2)
                                    Text(String(format: "%.2f × %.2f mm", item.width, item.height))
                                        .monospacedDigit()
                                    if item.builtIn {
                                        Label(
                                            item == .boa
                                                ? l("内置 · 可微调位置", "Built-in · Editable positions")
                                                : l("内置 · 已微调", "Built-in · Adjusted"),
                                            systemImage: "slider.horizontal.3"
                                        )
                                        .font(.caption)
                                    }
                                }.padding(11).frame(maxWidth: .infinity, alignment: .leading)
                                    .background(item.id == draft.id ? Color.stripe : .white).contentShape(
                                        Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }.frame(width: 222).box()
            VStack(spacing: 8) {
                HStack {
                    Text(l("名称", "Name"))
                    TextField("", text: $draft.name).disabled(draft.builtIn).frame(maxWidth: 250)
                    Spacer()
                    if let error { Text(error).foregroundStyle(Color.signal).font(.caption) }
                    Button(l("取消", "Cancel"), action: close)
                    Button(l("保存并使用", "Save & use")) { save() }
                        .buttonStyle(Classic(primary: true)).disabled(error != nil)
                }.bar()
                HStack(spacing: 8) {
                    VStack(spacing: 0) {
                        Label(l("字段位置 · 从左上角量起", "Positions from top left"), systemImage: "scope").panelHeading()
                        CheckPreview(check: w.current, profile: draft, l: l, editing: true, highlight: highlight)
                            .padding(12).background(Color.stripe.opacity(0.24))
                    }.box()
                    VStack(spacing: 0) {
                        Label(l("纸张与校准", "Paper and calibration"), systemImage: "slider.horizontal.3")
                            .panelHeading()
                        Grid(alignment: .leading, horizontalSpacing: 7, verticalSpacing: 8) {
                            GridRow {
                                Text(l("单位 mm", "Units mm"))
                                Text(l("宽 / X", "Width / X"))
                                Text(l("高 / Y", "Height / Y"))
                            }.font(.caption).foregroundStyle(Color.muted)
                            GridRow {
                                Text(l("支票尺寸", "Check"))
                                num("w", $draft.width)
                                num("h", $draft.height)
                            }
                            GridRow {
                                Text(l("打印纸张", "Print page"))
                                num("pw", $draft.pageWidth)
                                num("ph", $draft.pageHeight)
                            }
                            GridRow {
                                Text(l("实打比例 %", "Measured %"))
                                num("sx", $draft.scaleX)
                                num("sy", $draft.scaleY)
                            }
                            GridRow {
                                Text(l("实打偏移", "Offset"))
                                num("dx", $draft.offsetX)
                                num("dy", $draft.offsetY)
                            }
                        }.padding(10).disabled(draft.builtIn)
                        if draft.builtIn {
                            Text(
                                l(
                                    "可直接微调下方文字位置。要更改纸张、补偿、宽度或字号，请先复制模板。",
                                    "Adjust positions below. Copy to change paper, calibration, width or font size."
                                )
                            )
                            .font(.caption).foregroundStyle(Color.muted).padding(10)
                            .fixedSize(horizontal: false, vertical: true)
                        } else {
                            Button(l("纸张同支票，重置补偿", "Match paper and reset correction")) {
                                var copy = draft
                                copy.pageWidth = draft.width
                                copy.pageHeight = draft.height
                                copy.scaleX = 100
                                copy.scaleY = 100
                                copy.offsetX = 0
                                copy.offsetY = 0
                                load(copy)
                            }.disabled(draft.builtIn)
                            Text(
                                l(
                                    "实打比例 = 实测长度 ÷ 设计长度 × 100。偏移向右、向下为正。",
                                    "Measured % = printed length ÷ design length × 100. Right and down are positive."
                                )
                            )
                            .font(.caption).foregroundStyle(Color.muted).padding(10).fixedSize(
                                horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                    }.frame(width: 302).box()
                }
                VStack(spacing: 0) {
                    HStack {
                        Text(draft.builtIn ? l("文字位置微调", "Adjust positions") : l("字段设置", "Field settings"))
                        Spacer()
                        if draft.builtIn {
                            Text(l("直接输入毫米数，或用箭头每次移动 0.1 mm", "Enter millimeters or move 0.1 mm per click"))
                                .fontWeight(.regular)
                            Button {
                                load(.boa)
                                fieldRevision += 1
                            } label: {
                                Label(l("恢复默认", "Restore defaults"), systemImage: "arrow.counterclockwise")
                            }
                            .disabled(draft == .boa && invalid.isEmpty)
                            .help(l("恢复五个字段的默认位置，保存后生效", "Reset all five positions. Save to apply."))
                        } else {
                            Text(l("位置和最大宽度用 mm，字号用 pt", "Position and width in mm, font in pt")).fontWeight(
                                .regular)
                        }
                    }.panelHeading()
                    Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                        GridRow {
                            Text(l("字段", "Field")).frame(width: 120, alignment: .leading)
                            Text(l("距左", "Left"))
                            Text(l("距上", "Top"))
                            Text(l("最大宽度", "Max width"))
                            Text(l("字号", "Font size"))
                        }.foregroundStyle(Color.muted).font(.caption)
                        ForEach($draft.slots) { $slot in
                            GridRow {
                                Text(slot.field.title(l)).fontWeight(highlight == slot.field ? .bold : .regular)
                                position(slot.field, $slot.x, horizontal: true)
                                position(slot.field, $slot.y, horizontal: false)
                                num(slot.field.rawValue + "w", $slot.width).disabled(draft.builtIn)
                                num(slot.field.rawValue + "s", $slot.size).disabled(draft.builtIn)
                            }.onHover { on in if on { highlight = slot.field } }
                        }
                    }.id(fieldRevision).padding(10).frame(maxWidth: .infinity)
                }.box()
            }.id(draft.id)
        }.padding(8).onAppear { load(w.settings.active) }
            .alert(l("删除模板？", "Delete template?"), isPresented: $remove) {
                Button(l("删除", "Delete"), role: .destructive) {
                    w.settings.profiles.removeAll { $0.id == draft.id }
                    if w.settings.selectedID == draft.id { w.settings.selectedID = Profile.builtInID }
                    load(w.settings.builtIn)
                }
                Button(l("取消", "Cancel"), role: .cancel) {}
            }
            .alert(
                l("放弃当前修改？", "Discard unsaved changes?"),
                isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } })
            ) {
                Button(l("放弃", "Discard"), role: .destructive) { if let next = pending { load(next) } }
                Button(l("取消", "Cancel"), role: .cancel) {}
            }
    }
    func position(_ field: Field, _ value: Binding<Double>, horizontal: Bool) -> some View {
        let key = field.rawValue + (horizontal ? "x" : "y")
        return Millimeters(
            number: value, invalid: $invalid, key: key,
            nudge: draft.builtIn
                ? { sign in
                    highlight = field
                    value.wrappedValue = ((value.wrappedValue + sign * 0.1) * 100_000).rounded() / 100_000
                } : nil,
            horizontal: horizontal, label: field.title(l), language: l)
    }
    func num(_ id: String, _ binding: Binding<Double>) -> some View {
        Millimeters(number: binding, invalid: $invalid, key: id).frame(minWidth: 74, maxWidth: 110)
    }
}

struct Millimeters: View {
    @Binding var number: Double
    @Binding var invalid: Set<String>
    let key: String
    var nudge: ((Double) -> Void)? = nil
    var horizontal = true
    var label = ""
    var language = Language.zh
    @State private var raw = ""
    @FocusState var focus: Bool
    var display: String {
        number.formatted(
            .number.locale(Locale(identifier: "en_US")).grouping(.never).precision(.fractionLength(0...5)))
    }
    private func arrow(_ forward: Bool) -> some View {
        let direction = horizontal ? (forward ? "right" : "left") : (forward ? "down" : "up")
        let zh = horizontal ? (forward ? "右" : "左") : (forward ? "下" : "上")
        let hint = language("\(label)向\(zh)移动 0.1 mm", "Move \(label) \(direction) 0.1 mm")
        return Button {
            focus = false
            nudge?(forward ? 1 : -1)
        } label: {
            Image(systemName: "arrow." + direction).font(.system(size: 11, weight: .semibold))
                .frame(width: 12)
        }.accessibilityLabel(hint).help(hint).disabled(invalid.contains(key))
    }

    var body: some View {
        HStack(spacing: 3) {
            if nudge != nil { arrow(false) }
            input.frame(minWidth: 74, maxWidth: 96)
            if nudge != nil { arrow(true) }
        }
    }
    var input: some View {
        TextField(
            label.isEmpty ? "" : label + (horizontal ? language("距左", " left") : language("距上", " top")),
            text: Binding(
                get: { focus ? raw : (invalid.contains(key) ? raw : display) },
                set: { value in
                    raw = value
                    if let n = Double(value), n.isFinite, abs(n) <= 10000 {
                        invalid.remove(key)
                        number = n
                    } else {
                        invalid.insert(key)
                    }
                })
        ).monospacedDigit().multilineTextAlignment(.trailing)
            .focused($focus).onChange(of: focus) { _, f in if f && !invalid.contains(key) { raw = display } }
            .overlay { if invalid.contains(key) { Rectangle().stroke(Color.signal) } }
    }
}
