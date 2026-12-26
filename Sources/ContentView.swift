import SwiftUI

struct CallerPreset: Identifiable {
    let id = UUID()
    let name: String
    let number: String
}

struct ContentView: View {
    @EnvironmentObject private var callManager: CallManager

    @State private var callerName: String = "老板"
    @State private var callerNumber: String = "138 0013 8000"
    @State private var delaySeconds: Int = 5

    private let delayOptions: [Int] = [0, 3, 5, 10, 15, 30]
    private let presets: [CallerPreset] = [
        CallerPreset(name: "老板", number: "138 0013 8000"),
        CallerPreset(name: "妈妈", number: "139 1234 5678"),
        CallerPreset(name: "快递", number: "95311"),
        CallerPreset(name: "家里有事", number: "010-88886666")
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section("常用预设") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(presets) { preset in
                                Button(preset.name) {
                                    callerName = preset.name
                                    callerNumber = preset.number
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section("来电信息") {
                    TextField("来电人姓名", text: $callerName)
                    TextField("来电号码", text: $callerNumber)
                        .keyboardType(.phonePad)
                    Toggle("写入系统最近通话", isOn: $callManager.includeInRecents)
                }

                Section("延迟时间") {
                    Picker("延迟", selection: $delaySeconds) {
                        ForEach(delayOptions, id: \.self) { seconds in
                            Text(seconds == 0 ? "立即" : "\(seconds)秒").tag(seconds)
                        }
                    }
                    .pickerStyle(.segmented)

                    Stepper("自定义：\(delaySeconds) 秒", value: $delaySeconds, in: 0...60, step: 1)
                }

                Section("触发操作") {
                    if callManager.isCountingDown {
                        Button(role: .destructive) {
                            callManager.cancelCountdown()
                        } label: {
                            HStack {
                                Spacer()
                                Label("取消倒计时（\(callManager.remainingSeconds)s）", systemImage: "xmark.circle.fill")
                                    .font(.headline)
                                Spacer()
                            }
                        }
                    } else {
                        Button {
                            callManager.scheduleCall(
                                name: callerName,
                                number: callerNumber,
                                delaySeconds: delaySeconds
                            )
                        } label: {
                            HStack {
                                Spacer()
                                Label(
                                    delaySeconds == 0 ? "立即弹出虚拟来电" : "开始倒计时（\(delaySeconds) 秒后响铃）",
                                    systemImage: "phone.fill.arrow.down.left"
                                )
                                .font(.headline)
                                Spacer()
                            }
                        }
                    }

                    if callManager.isCallActive {
                        Button(role: .destructive) {
                            callManager.endActiveCall()
                        } label: {
                            HStack {
                                Spacer()
                                Label("挂断当前虚拟来电", systemImage: "phone.down.fill")
                                Spacer()
                            }
                        }
                    }
                }

                Section("状态") {
                    Text(callManager.statusText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }

                Section("快捷指令 / 轻点背面 URL") {
                    Text("fakecall://trigger?name=老板&number=13800138000&delay=5")
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                }
            }
            .navigationTitle("虚拟来电")
        }
    }
}
