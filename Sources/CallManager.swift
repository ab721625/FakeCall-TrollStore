import Foundation
import CallKit
import AVFoundation
import UIKit

final class CallManager: NSObject, ObservableObject, CXProviderDelegate {
    static let shared = CallManager()

    @Published var statusText: String = "就绪"
    @Published var remainingSeconds: Int = 0
    @Published var isCountingDown: Bool = false
    @Published var isCallActive: Bool = false
    @Published var includeInRecents: Bool = UserDefaults.standard.bool(forKey: "includeInRecents") {
        didSet {
            UserDefaults.standard.set(includeInRecents, forKey: "includeInRecents")
            reconfigureProvider()
        }
    }

    private var provider: CXProvider!
    private let callController = CXCallController()
    private var activeCallUUID: UUID?
    private var countdownTimer: Timer?
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    private var pendingName: String = "老板"
    private var pendingNumber: String = "138 0013 8000"

    private override init() {
        super.init()
        provider = makeProvider()
        provider.setDelegate(self, queue: nil)
    }

    private func makeProvider() -> CXProvider {
        let config = CXProviderConfiguration()
        config.supportsVideo = false
        config.maximumCallGroups = 1
        config.maximumCallsPerCallGroup = 1
        config.supportedHandleTypes = [.phoneNumber, .generic]
        config.includesCallsInRecents = includeInRecents
        return CXProvider(configuration: config)
    }

    private func reconfigureProvider() {
        provider.invalidate()
        provider = makeProvider()
        provider.setDelegate(self, queue: nil)
        DispatchQueue.main.async {
            self.statusText = self.includeInRecents ? "已开启：写入最近通话" : "已关闭：不写入最近通话"
        }
    }

    func scheduleCall(name: String, number: String, delaySeconds: Int) {
        cancelCountdown()

        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedNumber = number.trimmingCharacters(in: .whitespacesAndNewlines)
        pendingName = trimmedName.isEmpty ? "未知来电" : trimmedName
        pendingNumber = trimmedNumber.isEmpty ? "13800138000" : trimmedNumber

        if delaySeconds <= 0 {
            triggerIncomingCall(name: pendingName, number: pendingNumber)
            return
        }

        beginKeepAliveTask()
        isCountingDown = true
        remainingSeconds = delaySeconds
        statusText = "\(delaySeconds) 秒后来电（可锁屏等待）"

        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            if self.remainingSeconds > 1 {
                self.remainingSeconds -= 1
                self.statusText = "倒计时 \(self.remainingSeconds) 秒..."
            } else {
                let targetName = self.pendingName
                let targetNumber = self.pendingNumber
                self.stopTimerOnly()
                self.triggerIncomingCall(name: targetName, number: targetNumber)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        countdownTimer = timer
    }

    func cancelCountdown() {
        stopTimerOnly()
        endKeepAliveTask()
        statusText = "已取消"
    }

    private func stopTimerOnly() {
        countdownTimer?.invalidate()
        countdownTimer = nil
        isCountingDown = false
        remainingSeconds = 0
    }

    func triggerIncomingCall(name: String, number: String) {
        let uuid = UUID()
        let update = CXCallUpdate()
        update.remoteHandle = CXHandle(type: .phoneNumber, value: number)
        update.localizedCallerName = name
        update.hasVideo = false
        update.supportsHolding = true
        update.supportsDTMF = true
        update.supportsGrouping = false
        update.supportsUngrouping = false

        configureAudioSession()
        statusText = "正在呼叫 CallKit..."

        provider.reportNewIncomingCall(with: uuid, update: update) { [weak self] error in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if let error = error as NSError? {
                    self.isCallActive = false
                    self.activeCallUUID = nil
                    self.statusText = "CallKit 失败 (\(error.domain) #\(error.code)): \(error.localizedDescription)"
                } else {
                    self.isCallActive = true
                    self.activeCallUUID = uuid
                    self.statusText = "来电已弹出：\(name)"
                }
                self.endKeepAliveTask()
            }
        }
    }

    func endActiveCall() {
        guard let uuid = activeCallUUID else {
            statusText = "当前没有进行中的虚拟来电"
            return
        }
        let action = CXEndCallAction(call: uuid)
        let transaction = CXTransaction(action: action)
        callController.request(transaction) { [weak self] error in
            DispatchQueue.main.async {
                if let error = error {
                    self?.statusText = "挂断失败: \(error.localizedDescription)"
                } else {
                    self?.isCallActive = false
                    self?.activeCallUUID = nil
                    self?.statusText = "已挂断"
                }
            }
        }
    }

    func handleIncomingURL(_ url: URL) {
        guard url.scheme?.lowercased() == "fakecall" else { return }
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
        let items = components.queryItems ?? []
        let name = items.first(where: { $0.name == "name" })?.value ?? "老板"
        let number = items.first(where: { $0.name == "number" })?.value ?? "138 0013 8000"
        let delayString = items.first(where: { $0.name == "delay" })?.value ?? "5"
        let delay = max(0, min(120, Int(delayString) ?? 5))
        scheduleCall(name: name, number: number, delaySeconds: delay)
    }

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .voiceChat, options: [.allowBluetooth, .defaultToSpeaker])
        } catch {
            // Non-fatal; CallKit still handles ringing on supported devices.
        }
    }

    private func beginKeepAliveTask() {
        endKeepAliveTask()
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "FakeCallCountdown") { [weak self] in
            self?.endKeepAliveTask()
        }
    }

    private func endKeepAliveTask() {
        if backgroundTask != .invalid {
            UIApplication.shared.endBackgroundTask(backgroundTask)
            backgroundTask = .invalid
        }
    }

    // MARK: - CXProviderDelegate

    func providerDidReset(_ provider: CXProvider) {
        DispatchQueue.main.async {
            self.isCallActive = false
            self.activeCallUUID = nil
            self.statusText = "CallKit 已重置"
        }
    }

    func provider(_ provider: CXProvider, perform action: CXAnswerCallAction) {
        DispatchQueue.main.async {
            self.isCallActive = true
            self.activeCallUUID = action.callUUID
            self.statusText = "已接听虚拟来电"
        }
        action.fulfill()
    }

    func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
        DispatchQueue.main.async {
            self.isCallActive = false
            self.activeCallUUID = nil
            self.statusText = "通话已结束"
        }
        action.fulfill()
    }

    func provider(_ provider: CXProvider, perform action: CXSetHeldCallAction) {
        action.fulfill()
    }

    func provider(_ provider: CXProvider, perform action: CXSetMutedCallAction) {
        action.fulfill()
    }

    func provider(_ provider: CXProvider, didActivate audioSession: AVAudioSession) {
        // Audio session activated by system CallKit.
    }

    func provider(_ provider: CXProvider, didDeactivate audioSession: AVAudioSession) {
        // Audio session deactivated by system CallKit.
    }
}
