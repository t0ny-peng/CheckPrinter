import SwiftUI

struct EnvelopeView: View {
    @ObservedObject var w: Workspace
    @State private var guides = true
    @State private var selected: Envelope.Block?
    @State private var activeBox: UUID?
    @FocusState private var focused: Envelope.Block?
    var l: Language { w.lang }

    private func select(_ block: Envelope.Block) {
        selected = block
        if case .text(let id) = block { activeBox = id }
        focused = block
    }

    // Resolve bindings by ID so a delayed text edit cannot target a different box.
    private func binding<Value>(_ box: Envelope.TextBox, _ key: WritableKeyPath<Envelope.TextBox, Value>)
        -> Binding<Value>
    {
        Binding(
            get: {
                (w.envelope.boxes.first { $0.id == box.id } ?? box)[keyPath: key]
            },
            set: { value in
                guard let index = w.envelope.boxes.firstIndex(where: { $0.id == box.id }) else { return }
                w.envelope.boxes[index][keyPath: key] = value
            })
    }

    private func addBox() {
        guides = true
        let id = w.envelope.addBox()
        select(.text(id))
    }

    private func removeBox(_ id: UUID) {
        activeBox = w.envelope.removeBox(id, active: activeBox)
        if selected == .text(id) { selected = activeBox.map { .text($0) } }
    }

    private func savePositions() {
        w.settings.envelopePositions = w.envelope.positions == .init() ? nil : w.envelope.positions
    }

    var body: some View {
        let page = w.envelope.layout(l)
        let issue = page.issue
        HStack(spacing: 8) {
            VStack(spacing: 8) {
                addressEditor(page.sender, text: $w.envelope.sender, size: $w.envelope.fonts.sender)
                addressEditor(page.recipient, text: $w.envelope.recipient, size: $w.envelope.fonts.recipient)
                if let box = w.envelope.boxes.first(where: { $0.id == activeBox }) ?? w.envelope.boxes.last,
                    let field = page.boxes.first(where: { $0.block == .text(box.id) })
                {
                    addressEditor(field, text: binding(box, \.text), size: binding(box, \.fontSize))
                        .id(box.id)
                        .onAppear { if selected == field.block { focused = field.block } }
                }
                Label(l("退出应用后清空文字", "Text is cleared on quit"), systemImage: "lock")
                    .font(.caption).foregroundStyle(Color.muted).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 5).padding(.bottom, 3)
            }.frame(width: 336)
            VStack(spacing: 8) {
                VStack(spacing: 0) {
                    HStack {
                        Label(l("信封预览", "Envelope preview"), systemImage: "eye")
                        Spacer()
                        Button(action: addBox) {
                            Label(l("添加文本框", "Add text box"), systemImage: "plus.rectangle")
                        }
                        Button(l("重置地址位置", "Reset positions")) {
                            w.envelope.positions = .init()
                            savePositions()
                        }.disabled(w.envelope.positions == .init())
                        Divider().frame(height: 15)
                        Toggle(l("参考线（不打印）", "Guides (screen only)"), isOn: $guides).toggleStyle(.checkbox)
                    }.panelHeading()
                    EnvelopeCanvas(
                        envelope: $w.envelope, page: page, l: l, guides: guides,
                        selected: selected, select: select, remove: removeBox, savePositions: savePositions
                    )
                    .padding(18).background(Color(red: 0.94, green: 0.955, blue: 0.97))
                    HStack {
                        if let issue {
                            Label(issue, systemImage: "info.circle")
                                .foregroundStyle(
                                    w.envelope.recipient.isEmpty && page.sender.error == nil
                                        ? Color.muted : .signal)
                        } else {
                            Label(l("可打印", "Ready"), systemImage: "checkmark.circle").foregroundStyle(Color.aqua)
                        }
                        Spacer()
                        if guides && issue == nil {
                            Text(
                                l(
                                    "拖动框移动位置，拖动文本框右下角调整大小",
                                    "Drag to move · Drag a text box corner to resize")
                            )
                            .foregroundStyle(Color.muted)
                        }
                    }.font(.system(size: 12)).padding(.horizontal, 10).frame(height: 36)
                }.box()
                VStack(spacing: 0) {
                    Label(l("前部手动进纸槽", "Front manual feed slot"), systemImage: "tray.and.arrow.down")
                        .panelHeading()
                    HStack(spacing: 16) {
                        FeedDrawing(side: .right, envelope: true).frame(width: 155, height: 108)
                            .accessibilityLabel(
                                l(
                                    "信封正面朝上，蓝线标记顶边，左短边先进纸",
                                    "Face up, blue top edge on the right, left short edge first"))
                        VStack(alignment: .leading, spacing: 7) {
                            Text(
                                l(
                                    "正面朝上 · 顶边朝右 · 左短边先进",
                                    "Face up · Top edge right · Left edge first")
                            ).bold().foregroundStyle(Color.navy)
                            Text(
                                l(
                                    "蓝线是顶边，邮票位置靠近你。每次放一个信封。",
                                    "Blue marks the top. Keep the stamp end near you. Load one envelope at a time."
                                ))
                            Text(
                                l(
                                    "Brother 打印前打开后盖，拨下两侧绿色拨杆。完成后复位并关好后盖。",
                                    "Brother: open the rear cover and lower both green levers. Reset them and close the cover after printing."
                                )
                            )
                            .foregroundStyle(Color.muted)
                        }.fixedSize(horizontal: false, vertical: true).frame(
                            maxWidth: .infinity, alignment: .leading)
                        Button {
                            w.startEnvelope()
                        } label: {
                            Label(l("打印信封", "Print envelope"), systemImage: "printer.fill").bold()
                        }.buttonStyle(Classic(primary: true, tall: true)).keyboardShortcut("p")
                            .disabled(issue != nil).fixedSize()
                    }.padding(14)
                }.box()
            }
        }.padding(8)
            .onChange(of: focused) { _, block in
                if let block { selected = block }
            }
    }

    func addressEditor(_ address: Envelope.Address, text: Binding<String>, size: Binding<CGFloat>) -> some View {
        let sender = address.block == .sender
        let title = address.name
        return VStack(spacing: 0) {
            HStack {
                if case .text(let id) = address.block {
                    Menu {
                        ForEach(Array(w.envelope.boxes.enumerated()), id: \.element.id) { index, box in
                            let number = index + 1
                            let snippet = box.text.split(whereSeparator: { $0.isNewline }).first?.prefix(20) ?? ""
                            Button(l("文本框 ", "Text box ") + String(number) + "  " + String(snippet)) {
                                select(.text(box.id))
                            }
                        }
                        Divider()
                        Button(l("删除此文本框", "Delete text box"), role: .destructive) { removeBox(id) }
                    } label: {
                        HStack(spacing: 5) {
                            Label(title, systemImage: "textformat")
                            Image(systemName: "chevron.down").font(.caption2)
                        }
                    }.fixedSize()
                } else {
                    Label(title, systemImage: sender ? "arrow.up.right" : "arrow.down.left")
                }
                if sender { Text(l("选填", "Optional")).foregroundStyle(Color.muted).font(.caption) }
                Spacer()
                Text("\(address.lines.count) / \(address.limit) " + l("行", address.limit == 1 ? "line" : "lines"))
                    .monospacedDigit().foregroundStyle(
                        address.error != nil && !text.wrappedValue.isEmpty ? Color.signal : .muted)
            }.panelHeading()
            ZStack(alignment: .topLeading) {
                TextEditor(text: text)
                    .focused($focused, equals: address.block)
                    .scrollContentBackground(.hidden)
                    .autocorrectionDisabled()
                    .accessibilityLabel(title)
                if text.wrappedValue.isEmpty {
                    Text(
                        address.block.isText
                            ? l("输入文字", "Enter text")
                            : l(
                                "姓名或公司名称\n街道地址及门牌号\n城市、州及邮编",
                                "Name or company\nStreet address and unit\nCity, state and ZIP code")
                    )
                    .foregroundStyle(Color.secondary).padding(.horizontal, 5).allowsHitTesting(false)
                }
            }.font(.system(size: 15)).lineSpacing(4).padding(.vertical, 10).padding(.horizontal, 6)
            Divider()
            HStack(spacing: 7) {
                Text(l("打印字号", "Print size"))
                Button {
                    size.wrappedValue = address.fontSize - Envelope.FontSizes.step
                } label: {
                    Image(systemName: "minus")
                }
                .disabled(address.fontSize <= Envelope.FontSizes.range.lowerBound)
                .accessibilityLabel(title + l("缩小字号", " decrease size"))
                Text(String(format: "%.1f pt", address.fontSize))
                    .monospacedDigit().frame(width: 55)
                Button {
                    size.wrappedValue = address.fontSize + Envelope.FontSizes.step
                } label: {
                    Image(systemName: "plus")
                }
                .disabled(address.fontSize >= Envelope.FontSizes.range.upperBound)
                .accessibilityLabel(title + l("放大字号", " increase size"))
                Spacer()
                Button(l("恢复默认", "Reset")) { size.wrappedValue = address.block.defaultSize }
                    .disabled(address.fontSize == address.block.defaultSize)
                    .help(title + String(format: " · %.1f pt", address.block.defaultSize))
            }.font(.system(size: 12)).padding(.horizontal, 10).frame(height: 39)
                .background(Color.chrome.opacity(0.48))
        }.box()
    }
}

struct EnvelopePreview: View {
    let page: Envelope.Layout
    let l: Language
    let guides: Bool

    var body: some View {
        Canvas { c, size in
            let paper = CGRect(origin: .zero, size: Envelope.size)
            guard let geometry = PreviewGeometry(source: paper.size, size: size) else { return }
            let k = geometry.scale
            c.translateBy(x: geometry.paper.minX, y: geometry.paper.minY)
            c.scaleBy(x: k, y: k)
            c.fill(Path(paper), with: .color(.white))
            c.stroke(Path(paper), with: .color(.edge), lineWidth: 1 / k)
            if guides {
                let stroke = StrokeStyle(lineWidth: 0.8 / k, dash: [4, 3])
                let stamp = Envelope.stamp
                c.stroke(Path(stamp), with: .color(.edge), style: stroke)
                c.draw(
                    Text(l("邮票", "Stamp")).font(.system(size: 11)).foregroundColor(.muted),
                    at: CGPoint(x: stamp.midX, y: stamp.midY))
                for address in page.all {
                    let rect = address.bounds
                    let color: Color = address.error != nil && !address.lines.isEmpty ? .signal : .edge
                    c.stroke(Path(address.guideBounds), with: .color(color.opacity(0.8)), style: stroke)
                    if address.lines.isEmpty {
                        c.draw(
                            Text(address.name).font(.system(size: min(address.fontSize, 13)))
                                .foregroundColor(.muted),
                            at: rect.origin, anchor: .topLeading)
                    }
                }
            }
            c.withCGContext { ctx in
                ctx.saveGState()
                ctx.translateBy(x: 0, y: paper.height)
                ctx.scaleBy(x: 1, y: -1)
                page.draw(in: ctx)
                ctx.restoreGState()
            }
        }
    }
}
