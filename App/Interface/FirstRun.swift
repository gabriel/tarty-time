import AppCore
import SwiftUI

struct EmptyLibrary: View {
    let workspace: Workspace

    var body: some View {
        VStack(spacing: 16) {
            MachineArtwork(theme: .coast).frame(width: 210)
                .shadow(color: .black.opacity(0.10), radius: 6, y: 4)
            VStack(spacing: 8) {
                Text("Create Your First Virtual Machine").font(.title2.bold())
                Text("Start with a Tart image, install macOS or Linux, or import a machine from a .tvm archive.")
                    .foregroundStyle(.secondary).lineSpacing(2)
            }
            .frame(maxWidth: 344)
            HStack {
                Button("Pull Image…") { workspace.sheet = .pull }
                Button("New Virtual Machine…", systemImage: "plus") { workspace.sheet = .new }
                    .buttonStyle(.borderedProminent)
            }
            .controlSize(.large)
        }
        .multilineTextAlignment(.center)
        .padding()
    }
}

struct MissingTart: View {
    let workspace: Workspace
    @State private var confirmInstall = false

    var body: some View {
        VStack(spacing: 18) {
            MachineArtwork(theme: .coast).frame(width: 210)
            VStack(spacing: 8) {
                Text("Set Up Tart").font(.title.bold())
                Text("TartyTime uses the Tart command-line tool to run virtual machines on Apple silicon. Install it with Homebrew or choose an existing copy.")
                    .foregroundStyle(.secondary).lineSpacing(2)
            }
            .multilineTextAlignment(.center)
            HStack {
                Text(Homebrew.installCommand).monospaced().textSelection(.enabled)
                Spacer()
                Button("Copy Install Command", systemImage: "doc.on.doc") {
                    workspace.copy(Homebrew.installCommand)
                }
                .labelStyle(.iconOnly)
                .help("Copy Install Command")
            }
            .padding(12).background(.quaternary, in: .rect(cornerRadius: 10))
            if let status = workspace.installStatus {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Installing Tart…").fontWeight(.medium)
                }
                Text(status).font(.callout).lineLimit(2).truncationMode(.middle)
            } else {
                HStack {
                    Button("Choose Tart…") { workspace.chooseTart() }
                    Button("Check Again") {
                        workspace.setExecutable(workspace.customPath)
                        if workspace.client.executable == nil {
                            workspace.notify("Tart is still unavailable. Install Tart or choose an existing copy.")
                        }
                    }
                    if workspace.homebrew != nil, workspace.customPath.isEmpty {
                        Button("Install Tart…") { confirmInstall = true }
                            .buttonStyle(.borderedProminent)
                    }
                }
                .controlSize(.large)
                if !workspace.customPath.isEmpty {
                    Button("Use Automatic Detection") { workspace.setExecutable("") }
                }
            }
            Link("Tart Installation Guide", destination: URL(string: "https://tart.run/quick-start/")!)
        }
        .frame(maxWidth: 430)
        .padding()
        .alert("Install Tart with Homebrew?", isPresented: $confirmInstall) {
            Button("Cancel", role: .cancel) {}
            Button("Install") { Task { await workspace.installTart() } }
        } message: {
            Text("TartyTime will run “\(Homebrew.installCommand)” to download Tart and its dependencies. Keep TartyTime open until installation finishes.")
        }
    }
}

extension Workspace {
    func chooseTart() {
        let panel = NSOpenPanel()
        panel.title = "Choose the Tart executable or tart.app"
        panel.prompt = "Choose"
        panel.directoryURL = URL(filePath: "/opt/homebrew/bin")
        guard panel.runModal() == .OK, var url = panel.url else { return }
        if url.pathExtension.lowercased() == "app" { url.append(path: "Contents/MacOS/tart") }
        guard url.lastPathComponent == "tart", TartClient.locate(override: url.path) != nil else {
            let alert = NSAlert()
            alert.messageText = "Choose the Tart executable"
            alert.informativeText = "Select the executable named tart or the tart.app application."
            alert.runModal()
            return
        }
        setExecutable(url.path)
    }
}
