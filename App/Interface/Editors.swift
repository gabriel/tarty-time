import SwiftUI

struct SheetHeader: View {
    let title: String
    let symbol: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.title2).foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text(title).font(.title3.bold()).lineLimit(2).truncationMode(.middle)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 4)
    }
}

struct SheetActions: View {
    @Environment(\.dismiss) private var dismiss
    let label: String
    var error: String?
    var disabled = false
    var saving = false
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let error {
                Label(error, systemImage: "exclamationmark.circle")
                    .foregroundStyle(.red).font(.callout)
                    .lineLimit(4).fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .padding(.horizontal, 20).padding(.bottom, 12)
            }
            Divider()
            HStack {
                Spacer()
                if saving { ProgressView().controlSize(.small) }
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).disabled(saving)
                Button(label, action: action)
                    .keyboardShortcut(.defaultAction).disabled(disabled || error != nil || saving)
            }
            .padding(.horizontal, 20).padding(.vertical, 14)
        }
    }
}

struct NumberControl: View {
    let label: String
    @Binding var text: String
    let range: ClosedRange<Int>
    var step = 1
    var unit = ""

    var body: some View {
        HStack(spacing: 5) {
            TextField(label, text: $text)
                .labelsHidden().accessibilityLabel(Text(label))
                .multilineTextAlignment(.trailing).monospacedDigit()
                .textFieldStyle(.roundedBorder).frame(width: 72)
            if !unit.isEmpty { Text(unit).foregroundStyle(.secondary) }
            Stepper(label, value: Binding(
                get: { min(max(Int(text) ?? range.lowerBound, range.lowerBound), range.upperBound) },
                set: { text = String($0) }
            ), in: range, step: step)
            .labelsHidden()
            .accessibilityLabel(Text(label))
            .accessibilityValue(Text(text))
        }
        .accessibilityElement(children: .contain)
    }
}
