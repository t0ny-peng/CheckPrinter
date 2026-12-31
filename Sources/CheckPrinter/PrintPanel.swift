import SwiftUI

struct PrintPanel: View {
    @ObservedObject var s: PrintSession
    let close: () -> Void
    var l: Language { s.l }
    var b: Batch { s.batch }
    var title: String {
        switch b.content {
        case .envelope: return l("确认打印信封", "Confirm envelope")
        case .checks(_, _, let proof): return proof ? l("校准试打", "Alignment test") : l("确认打印", "Confirm print")
        }
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label(title, systemImage: "printer")
                Spacer()
                Text("\(b.index+1) / \(b.count)").monospacedDigit()
            }.panelHeading()
            VStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 15) {
                    FeedDrawing(side: b.ticket.feed, envelope: b.envelope != nil).frame(width: 138, height: 100)
                    VStack(alignment: .leading, spacing: 6) {
                        switch b.content {
                        case .envelope: Text(l("标准 #10 信封", "US #10 envelope")).bold()
                        case .checks(_, let profile, _): Text(profile.name).bold()
                        }
                        Text(b.ticket.printer.replacingOccurrences(of: "_", with: " ")).lineLimit(1)
                        Text(l("正面朝上 · ", "Face up · ") + b.ticket.feed.title(l)).foregroundStyle(Color.navy)
                            .bold()
                        Text(b.ticket.feed.edge(l))
                    }
                    Spacer()
                }
                switch b.content {
                case .envelope(let address):
                    EnvelopePreview(page: address.layout(l), l: l, guides: false).frame(height: 186)
                    Text(
                        l(
                            "打印完成后，请复位两侧绿色拨杆并关好后盖。",
                            "After printing, reset both green levers and close the rear cover.")
                    ).font(.caption)
                case .checks(_, _, true):
                    Text(l("使用测试纸，只打印十字标记和刻度。", "Load test paper for guides and scale marks only."))
                case .checks(let list, _, false):
                    let check = list[b.index]
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(check.name).font(.headline)
                            Spacer()
                            Text("$" + (check.money?.number ?? "")).font(
                                .system(size: 20, weight: .bold, design: .monospaced)
                            )
                            .foregroundStyle(Color.navy)
                        }
                        Text(check.money?.words ?? "")
                        Text(check.dateText + "    " + check.memo).foregroundStyle(Color.muted)
                    }.padding(12).box()
                }
                controls.id(b.index)
            }.padding(16)
        }.frame(width: 470).font(.system(size: 13)).buttonStyle(Classic()).foregroundStyle(Color.ink)
            .background(Color.chrome).interactiveDismissDisabled(s.busy)
    }
    @ViewBuilder var controls: some View {
        switch b.phase {
        case .load:
            if b.envelope != nil {
                Text(
                    l(
                        "请打开后盖，拨下两侧绿色拨杆，再从前部手动进纸槽放入一个信封。",
                        "Open the rear cover, lower both green levers and load one envelope in the front manual slot."
                    )
                ).bold()
            } else {
                Text(
                    b.index > 0
                        ? l("上一张已完成，请放入下一张支票纸。", "Previous check completed. Load the next check.")
                        : l("请在手动进纸槽放入一张纸，确认方向。", "Load one sheet in the manual slot and check its orientation.")
                )
                .bold()
            }
            HStack {
                Button(b.index == 0 ? l("取消", "Cancel") : l("停止后续打印", "Stop batch"), action: close)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button {
                    Task { await s.printOne() }
                } label: {
                    Label(l("已放好，打印这一张", "Paper ready · Print one"), systemImage: "printer.fill")
                }.buttonStyle(Classic(primary: true, tall: true))
            }
        case .submitting:
            HStack {
                ProgressView().controlSize(.small)
                Text(l("正在提交…", "Submitting…"))
            }
        case .tracking(let job):
            HStack {
                ProgressView().controlSize(.small)
                Text(l("等待打印机完成任务 ", "Waiting for job ") + "#\(job)")
            }
            Text(l("要取消当前任务，请使用 macOS 打印中心。", "Use Print Center to cancel the current job.")).font(.caption)
        case .finished:
            HStack {
                Label(l("打印完成", "Printing complete"), systemImage: "checkmark.circle.fill").foregroundStyle(
                    Color.aqua)
                Spacer()
                Button(l("完成", "Done"), action: close).keyboardShortcut(.defaultAction)
            }
        case .uncertain(let id, let reason):
            Text(l("无法确认是否出纸。请先检查打印中心，避免重复打印。", "Status uncertain. Check Print Center before printing again."))
                .foregroundStyle(Color.signal)
            if !reason.isEmpty { Text(reason).font(.caption) }
            HStack {
                Button(l("关闭", "Close"), action: close)
                Spacer()
                if let id { Button(l("重新查询", "Check status") + " #\(id)") { Task { await s.track(id) } } }
            }
        case .notSubmitted(let reason):
            Text(l("未提交打印任务。", "No job was submitted. ") + reason).foregroundStyle(Color.signal)
            Button(l("关闭", "Close"), action: close)
        case .stopped(let reason):
            Text(l("任务已停止。请核对出纸情况。", "Job stopped. Check the output before resuming.") + " " + reason)
                .foregroundStyle(Color.signal)
            Button(l("关闭", "Close"), action: close)
        }
    }
}
