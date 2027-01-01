import SwiftUI

struct ActivityView: View {
    let workspace: Workspace

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Activity").font(.headline)
                Spacer()
                Button("Clear Finished") { workspace.clearFinished() }
                    .disabled(!workspace.activities.contains { !$0.isPending })
                    .controlSize(.small)
            }
            .padding(14)
            Divider()
            if workspace.activities.isEmpty {
                ContentUnavailableView("No Activity", systemImage: "clock",
                                       description: Text("Tasks from this session will appear here."))
                    .frame(height: 170)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(workspace.activities) { task in
                            ActivityRow(task: task)
                            if task.id != workspace.activities.last?.id { Divider() }
                        }
                    }
                    .padding(.horizontal, 14)
                }
                .frame(height: 280)
            }
        }
        .frame(width: 355)
    }
}

private struct ActivityRow: View {
    let task: Activity

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Group {
                switch task.phase {
                case .working: ProgressView().controlSize(.small)
                case .completed: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel("Finished")
                case .failed: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).accessibilityLabel("Failed")
                case .cancelled: Image(systemName: "xmark.circle").foregroundStyle(.secondary).accessibilityLabel("Cancelled")
                }
            }
            .frame(width: 16, height: 17)
            VStack(alignment: .leading, spacing: 4) {
                Text(task.title).fontWeight(.medium)
                if !task.message.isEmpty {
                    Text(task.message).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        .font(.callout).foregroundStyle(.secondary)
                }
                Text(task.start, style: .time).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if task.isTransfer && task.isPending {
                Button("Cancel", systemImage: "xmark.circle.fill") { task.task?.cancel() }
                    .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
                    .help("Cancel \(task.title)")
            }
        }
        .padding(.vertical, 11)
    }
}
