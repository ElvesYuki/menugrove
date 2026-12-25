import GroveCore
import ServiceManagement
import SwiftUI

struct LoginItem: View {
    @State private var status = SMAppService.mainApp.status
    @State private var busy = false
    @State private var failure = ""

    var body: some View {
        VStack(spacing: 6) {
            Toggle(L("登录时启动"), isOn: Binding(get: {
                status == .enabled || status == .requiresApproval
            }, set: { enabled in update(enabled) }))
                .toggleStyle(.switch).controlSize(.small).labelsHidden()
                .accessibilityLabel(L("登录时启动 MenuGrove"))
                .disabled(busy)
            Text(L("登录时启动")).font(.caption)
            if status == .requiresApproval {
                Button(L("前往批准")) { SMAppService.openSystemSettingsLoginItems() }
                    .buttonStyle(.link).font(.caption)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            status = SMAppService.mainApp.status
        }
        .alert(L("登录项设置失败"), isPresented: Binding(get: { !failure.isEmpty }, set: { if !$0 { failure = "" } })) {
            Button(L("好"), role: .cancel) {}
        } message: { Text(failure) }
    }

    private func update(_ enabled: Bool) {
        guard !busy else { return }
        busy = true
        Task {
            let service = SMAppService.mainApp
            do {
                if enabled { try service.register() }
                else { try await service.unregister() }
            } catch { failure = error.localizedDescription }
            status = service.status
            busy = false
        }
    }
}
