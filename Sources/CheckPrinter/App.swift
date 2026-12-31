import SwiftUI

@main struct CheckPrinterApp: App {
    @StateObject private var work = Workspace()
    var body: some Scene {
        Window("CheckPrinter", id: "main") {
            MainView(w: work)
                .frame(minWidth: 1060, minHeight: 675)
                .preferredColorScheme(.light)
                .environment(\.locale, Locale(identifier: work.lang == .zh ? "zh_CN" : "en_US"))
                .onAppear {
                    NSApp.setActivationPolicy(.regular)
                    NSApp.activate(ignoringOtherApps: true)
                }
                .task { await work.refreshPrinters() }
        }
        .defaultSize(width: 1200, height: 780)
        .windowResizability(.contentMinSize)
    }
}

struct MainView: View {
    @ObservedObject var w: Workspace
    private enum Tab { case checks, envelopes, templates }
    @State private var tab = Tab.checks
    @State private var guides = true
    @State private var deleting = false
    var l: Language { w.lang }
    var p: Profile { w.settings.active }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Button {
                    tab = .checks
                } label: {
                    Label(l("支票打印", "Checks"), systemImage: "doc.text").bold()
                }.buttonStyle(Classic(selected: tab == .checks))
                Button {
                    tab = .envelopes
                } label: {
                    Label(l("信封打印", "Envelopes"), systemImage: "envelope")
                }.buttonStyle(Classic(selected: tab == .envelopes))
                Button {
                    tab = .templates
                } label: {
                    Label(l("模板管理", "Templates"), systemImage: "ruler")
                }.buttonStyle(Classic(selected: tab == .templates))
                Spacer()
                if tab != .templates {
                    Button {
                        if tab == .envelopes { w.exportEnvelope() } else { w.export() }
                    } label: {
                        Label(l("导出 PDF", "Export PDF"), systemImage: "square.and.arrow.up")
                    }
                    .keyboardShortcut("e")
                }
                if tab == .checks {
                    Button {
                        w.start(proof: true)
                    } label: {
                        Label(l("打印校准页", "Print test"), systemImage: "scope")
                    }
                }
                Divider().frame(height: 17)
                Menu {
                    Button("简体中文") { w.settings.language = .zh }
                    Button("English") { w.settings.language = .en }
                } label: {
                    Label(l("中", "EN"), systemImage: "globe")
                }.fixedSize()
            }.bar()
            if tab == .templates {
                Templates(w: w, close: { tab = .checks })
            } else {
                HStack(spacing: 8) {
                    if tab == .envelopes {
                        Label(l("标准 #10 信封", "US #10 envelope"), systemImage: "envelope")
                        Text("9½ × 4⅛ in").foregroundStyle(Color.muted)
                    } else {
                        Label(l("模板", "Template"), systemImage: "rectangle.on.rectangle")
                        Picker("", selection: $w.settings.selectedID) {
                            ForEach(w.settings.all) { Text($0.name).tag($0.id) }
                        }.labelsHidden().frame(width: 222)
                        Text(String(format: "%.2f × %.2f mm", p.width, p.height)).monospacedDigit()
                            .foregroundStyle(
                                Color.muted)
                    }
                    Spacer()
                    Label(l("打印机", "Printer"), systemImage: "printer")
                    Picker("", selection: $w.settings.printer) {
                        ForEach(Array(Set(w.printers + [w.settings.printer])).sorted(), id: \.self) { name in
                            Text(name.replacingOccurrences(of: "_", with: " ")).tag(name)
                        }
                    }.labelsHidden().frame(width: 256)
                    Button {
                        Task { await w.refreshPrinters() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .help(l("刷新打印机列表", "Refresh printers"))
                }.bar()
                if tab == .envelopes {
                    EnvelopeView(w: w)
                } else {
                    HStack(spacing: 8) {
                        queue.frame(width: 236)
                        VStack(spacing: 8) {
                            editor
                            HStack(spacing: 8) {
                                preview
                                feed.frame(width: 238)
                            }
                        }
                    }.padding(8)
                }
            }
            HStack(spacing: 9) {
                let connected = w.printers.contains(w.settings.printer)
                Circle().fill(connected ? Color.aqua : .signal).frame(width: 8, height: 8)
                Text(connected ? l("已找到打印机", "Printer installed") : l("未找到打印机", "Printer unavailable"))
                    .help(w.printerMessage)
                Divider().frame(height: 15)
                Text(l("手动进纸 · 单面", "Manual feed · Single-sided"))
                Text(
                    tab == .envelopes
                        ? "241.30 × 104.78 mm" : String(format: "%.2f × %.2f mm", p.pageWidth, p.pageHeight)
                ).monospacedDigit()
                Spacer()
                Text(w.status).lineLimit(1).truncationMode(.middle).help(w.status)
                Text(
                    "CheckPrinter  "
                        + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
                            ?? "Dev")
                ).foregroundStyle(Color.muted)
            }.font(.system(size: 11)).bar(26)
        }
        .background(Color.chrome).foregroundStyle(Color.ink)
        .font(.system(size: 13)).buttonStyle(Classic())
        .sheet(item: $w.session) { s in PrintPanel(s: s) { w.session = nil } }
        .alert(
            l("请检查", "Check settings"),
            isPresented: Binding(get: { w.notice != nil }, set: { if !$0 { w.notice = nil } })
        ) {
            Button(l("知道了", "OK")) { w.notice = nil }
        } message: {
            Text(w.notice ?? "")
        }
        .alert(l("移除当前支票？", "Remove this check?"), isPresented: $deleting) {
            Button(l("移除", "Remove"), role: .destructive) { w.remove() }
            Button(l("取消", "Cancel"), role: .cancel) {}
        }
    }
    var queue: some View {
        VStack(spacing: 0) {
            HStack {
                Label(l("打印列表", "Print queue"), systemImage: "list.number")
                Spacer()
                Text("\(w.pending.count) " + l("待打印", "pending")).monospacedDigit()
            }.panelHeading()
            HStack(spacing: 5) {
                Button {
                    w.add(copy: false)
                } label: {
                    Label(l("新增", "New"), systemImage: "plus")
                }.keyboardShortcut("n")
                Button {
                    w.add(copy: true)
                } label: {
                    Label(l("复制", "Copy"), systemImage: "plus.square.on.square")
                }.keyboardShortcut("d")
                Spacer()
                Button {
                    deleting = true
                } label: {
                    Image(systemName: "trash")
                }.help(l("移除当前支票", "Remove selected check"))
            }.bar()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(w.checks.enumerated()), id: \.element.id) { i, c in
                            let active = w.selection == i
                            Button {
                                w.selection = i
                            } label: {
                                HStack(spacing: 9) {
                                    Text(String(format: "%02d", i + 1)).font(.system(.body, design: .monospaced))
                                        .foregroundStyle(active ? Color.cobalt : Color.muted)
                                    VStack(alignment: .leading, spacing: 5) {
                                        HStack {
                                            Text(c.name.isEmpty ? l("未填写收款人", "New check") : c.name).fontWeight(
                                                .semibold
                                            ).lineLimit(1)
                                            Spacer(minLength: 3)
                                            if w.printed.contains(c.id) {
                                                Image(systemName: "checkmark.circle.fill").foregroundStyle(
                                                    Color.aqua)
                                            }
                                        }
                                        HStack {
                                            Text(c.dateText).foregroundStyle(Color.muted)
                                            Spacer()
                                            Text("$" + (c.money?.number ?? "—")).foregroundStyle(Color.navy).bold()
                                        }.font(.system(size: 11)).monospacedDigit().lineLimit(1)
                                    }
                                }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
                                    .background(active ? Color.stripe : .white)
                                    .overlay(alignment: .leading) { if active { Color.cobalt.frame(width: 3) } }
                                    .overlay(alignment: .bottom) { Color.edge.opacity(0.45).frame(height: 1) }
                                    .contentShape(Rectangle())
                            }.buttonStyle(.plain).id(c.id)
                        }
                    }
                }.onChange(of: w.current.id) { _, id in proxy.scrollTo(id) }
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(l("待打印合计", "Pending total")).foregroundStyle(Color.muted)
                let cents = w.pending.reduce(0) { $0 + ($1.money?.cents ?? 0) }
                Text("$\(cents/100)." + String(format: "%02d", cents % 100))
                    .font(.system(size: 23, weight: .semibold, design: .monospaced)).foregroundStyle(Color.aqua)
                    .lineLimit(1).minimumScaleFactor(0.55)
                Text(l("关闭应用后不保留支票内容", "Checks are cleared on quit")).font(.caption).foregroundStyle(Color.muted)
            }.padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Color.chrome.opacity(0.68))
        }.box()
    }
    var editor: some View {
        VStack(spacing: 0) {
            HStack {
                Label(l("填写支票", "Check details"), systemImage: "square.and.pencil")
                Text(String(format: "  %02d / %02d", w.selection + 1, w.checks.count)).monospacedDigit()
                Spacer()
                if w.printed.contains(w.current.id) {
                    Label(l("已打印 · 复制后可修改", "Printed · Copy to edit"), systemImage: "checkmark.circle.fill")
                        .foregroundStyle(Color.aqua)
                }
                Text("USD")
            }.panelHeading()
            CheckForm(c: w.currentBinding, l: l)
                .id(w.current.id).disabled(w.printed.contains(w.current.id))
        }.box()
    }
    var preview: some View {
        VStack(spacing: 0) {
            HStack {
                Label(l("票面预览", "Check preview"), systemImage: "eye")
                if !w.printed.contains(w.current.id) {
                    Text(l("点击字段即可编辑", "Click a field to edit"))
                        .font(.caption).foregroundStyle(Color.muted)
                }
                Spacer()
                Toggle(l("参考线（不打印）", "Guides (screen only)"), isOn: $guides).toggleStyle(.checkbox)
            }.panelHeading()
            Group {
                if w.printed.contains(w.current.id) {
                    CheckPreview(check: w.current, profile: p, l: l, guides: guides)
                } else {
                    EditablePreview(check: w.currentBinding, profile: p, l: l, guides: guides)
                        .id(w.current.id)
                }
            }.padding(15).background(Color(red: 0.94, green: 0.955, blue: 0.97))
            HStack {
                if let error = validation {
                    Label(error, systemImage: "info.circle").foregroundStyle(
                        w.current.payee.isEmpty || w.current.amount.isEmpty ? Color.muted : .signal)
                } else {
                    Label(l("可打印", "Ready"), systemImage: "checkmark.circle").foregroundStyle(Color.aqua)
                }
                Spacer()
                Text(String(format: "X %.2f%%   Y %.2f%%", 10000 / p.scaleX, 10000 / p.scaleY))
                    .foregroundStyle(Color.muted).help(l("打印补偿比例", "Print compensation"))
            }.font(.system(size: 11)).lineLimit(2).padding(.horizontal, 10).frame(height: 32)
        }.box()
    }
    var validation: String? {
        do {
            _ = try Document.layout(w.current, p, l)
            return nil
        } catch { return error.localizedDescription }
    }
    var feed: some View {
        VStack(spacing: 0) {
            Label(l("进纸方向", "Paper orientation"), systemImage: "tray.and.arrow.down").panelHeading()
            VStack(alignment: .leading, spacing: 10) {
                FeedSelector(feed: $w.settings.feed, l: l)
                Text(l("正面朝上，", "Face up · ") + w.settings.feed.edge(l)).bold()
                Text(l("蓝线为支票顶边，箭头指向打印机。", "Blue line marks the top. Arrow points to the printer."))
                    .font(.caption).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
                if p.builtIn && (w.settings.feed == .left || w.settings.printer != Profile.brother) {
                    Text(l("此组合未校准，请先试打。", "Untested setup. Print a test first.")).foregroundStyle(Color.signal)
                        .font(.caption)
                }
                Spacer(minLength: 0)
                Button {
                    w.start()
                } label: {
                    Label(l("打印当前支票", "Print current"), systemImage: "printer.fill").bold().frame(
                        maxWidth: .infinity)
                }.buttonStyle(Classic(primary: true, tall: true)).keyboardShortcut("p").disabled(
                    w.printed.contains(w.current.id))
                Button {
                    w.start(all: true)
                } label: {
                    Label(
                        l("打印待办列表", "Print pending") + "  (\(w.pending.count))", systemImage: "square.stack.3d.up"
                    )
                    .frame(maxWidth: .infinity)
                }.buttonStyle(Classic(tall: true)).disabled(w.pending.isEmpty)
            }.padding(11)
        }.box()
    }
}

struct CheckForm: View {
    @Binding var c: Check
    let l: Language
    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 11) {
            GridRow {
                Text(l("收款人", "Payee"))
                TextField(l("个人或公司名称", "Person or company"), text: $c.payee).frame(maxWidth: .infinity)
                Text(l("日期", "Date"))
                HStack {
                    DatePicker("", selection: $c.date, displayedComponents: .date).labelsHidden().datePickerStyle(
                        .field)
                    Button(l("今天", "Today")) { c.date = Date() }
                }
            }
            GridRow {
                Text(l("大写金额", "In words"))
                Text(c.money?.words ?? l("输入金额后自动生成英文拼写", "Enter an amount to generate the wording"))
                    .foregroundStyle(c.money == nil ? Color.muted : .navy).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 20, alignment: .leading)
                    .gridCellUnsizedAxes(.horizontal)
                Text(l("金额", "Amount"))
                HStack {
                    Text("$").foregroundStyle(Color.navy).bold()
                    TextField("0.00", text: $c.amount).font(
                        .system(size: 17, weight: .medium, design: .monospaced)
                    )
                    .multilineTextAlignment(.trailing).frame(minWidth: 127, maxWidth: 178)
                }
            }
            GridRow {
                Text(l("备注", "Memo"))
                TextField(l("选填", "Optional"), text: $c.memo)
                    .gridCellColumns(3).frame(maxWidth: .infinity)
            }
        }.textFieldStyle(.roundedBorder).padding(14)
    }
}
