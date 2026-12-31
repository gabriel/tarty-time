import AppCore
import SwiftUI

struct ConnectionView: View {
    let workspace: Workspace
    let machine: Machine
    @Environment(\.scenePhase) private var phase
    @State private var address = ""
    @State private var checkingAddress = false
    @State private var checkingAgent = false
    @State private var agentStatus = ""

    private var user: String {
        let user = workspace.options(for: machine).sshUser
        return user.isEmpty ? workspace.sshUser : user
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Connection")
            DetailGroup {
                DetailRow("SSH", symbol: "terminal", color: .primary) {
                    if let connection = SSHConnection(address: address, user: user) {
                        Text("\(user)@\(address)").textSelection(.enabled)
                            .font(.system(.callout, design: .monospaced))
                            .fixedSize(horizontal: false, vertical: true)
                            .layoutPriority(1)
                        Button("Copy SSH Command", systemImage: "doc.on.doc") { workspace.copy(connection.command) }
                            .labelStyle(.iconOnly).help("Copy SSH Command")
                        Button("Open in Terminal") { open(connection) }.fixedSize()
                    } else if !Validation.user(user) {
                        Text("Set an SSH user in Settings")
                    } else {
                        Text(checkingAddress ? "Finding address…" : "Waiting for an IP address")
                        Button("Retry", systemImage: "arrow.clockwise") {
                            Task { await findAddress() }
                        }
                        .labelStyle(.iconOnly).help("Retry IP Lookup").disabled(checkingAddress)
                    }
                }
                Divider()
                DetailRow("Guest Agent", symbol: "point.3.connected.trianglepath.dotted", color: .teal) {
                    if checkingAgent { ProgressView().controlSize(.small) }
                    if !agentStatus.isEmpty { Text(agentStatus) }
                    Button("Check") { Task { await checkAgent() } }
                        .disabled(checkingAgent)
                        .help("Ask the guest agent to echo a test message with tart exec")
                }
            }
        }
        .task(id: phase) {
            repeat {
                await findAddress()
                guard phase == .active else { break }
                do { try await Task.sleep(for: .seconds(address.isEmpty ? 5 : 30)) }
                catch { break }
            } while !Task.isCancelled
        }
    }

    private func findAddress() async {
        guard !checkingAddress else { return }
        checkingAddress = true
        defer { checkingAddress = false }
        do {
            address = try await workspace.client.execute(.ip(machine))
        } catch is CancellationError {
            return
        } catch {
            address = ""
        }
    }

    private func checkAgent() async {
        checkingAgent = true
        defer { checkingAgent = false }
        do {
            let response = try await workspace.client.execute(.checkAgent(machine))
            agentStatus = response == "connected" ? "Connected" : "Unexpected response"
        } catch is CancellationError {
            return
        } catch {
            agentStatus = "Unavailable"
            workspace.toasts.show(
                "Check that the guest agent is running inside “\(machine.name)”.\n\(error.localizedDescription)",
                severity: .warning
            )
        }
    }

    private func open(_ connection: SSHConnection) {
        guard let url = connection.url,
              let terminal = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else {
            workspace.toasts.show("Couldn’t find Terminal. Copy the SSH command instead.", severity: .error)
            return
        }
        NSWorkspace.shared.open([url], withApplicationAt: terminal, configuration: .init()) { _, error in
            if let error { Task { @MainActor in workspace.toasts.report(error) } }
        }
    }
}
