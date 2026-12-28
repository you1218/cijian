import SwiftUI
import UIKit

struct WheelSheet<Content: View>: View {
    let title: String
    let onCancel: () -> Void
    let onDone: () -> Void
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(L10n.t("取消", "Cancel"), action: onCancel)
                Spacer()
                Text(title)
                    .font(.headline)
                Spacer()
                Button(L10n.t("完成", "Done"), action: onDone)
                    .fontWeight(.semibold)
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 2)

            content
                .frame(maxWidth: .infinity)
                .frame(height: 216)
        }
        .presentationDetents([.height(286)])
        .presentationDragIndicator(.visible)
    }
}

struct NameWheelPicker: UIViewRepresentable {
    let names: [String]
    @Binding var selection: String

    func makeCoordinator() -> Coordinator {
        Coordinator(names: names, selection: $selection)
    }

    func makeUIView(context: Context) -> UIPickerView {
        let picker = UIPickerView()
        picker.dataSource = context.coordinator
        picker.delegate = context.coordinator
        configureWheelPicker(picker)
        if let index = names.firstIndex(of: selection) {
            picker.selectRow(index, inComponent: 0, animated: false)
        }
        return picker
    }

    func updateUIView(_ picker: UIPickerView, context: Context) {
        let namesChanged = context.coordinator.names != names
        context.coordinator.names = names
        context.coordinator.selection = $selection
        if namesChanged {
            picker.reloadAllComponents()
        }
        if let index = names.firstIndex(of: selection), picker.selectedRow(inComponent: 0) != index {
            picker.selectRow(index, inComponent: 0, animated: false)
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIPickerView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? uiView.bounds.width, height: 216)
    }

    final class Coordinator: NSObject, UIPickerViewDataSource, UIPickerViewDelegate {
        var names: [String]
        var selection: Binding<String>

        init(names: [String], selection: Binding<String>) {
            self.names = names
            self.selection = selection
        }

        func numberOfComponents(in pickerView: UIPickerView) -> Int { 1 }

        func pickerView(_ pickerView: UIPickerView, numberOfRowsInComponent component: Int) -> Int {
            names.count
        }

        func pickerView(_ pickerView: UIPickerView, titleForRow row: Int, forComponent component: Int) -> String? {
            guard names.indices.contains(row) else { return nil }
            return names[row]
        }

        func pickerView(_ pickerView: UIPickerView, didSelectRow row: Int, inComponent component: Int) {
            guard names.indices.contains(row) else { return }
            selection.wrappedValue = names[row]
        }
    }
}

func configureWheelPicker(_ picker: UIPickerView) {
    picker.translatesAutoresizingMaskIntoConstraints = false
    picker.heightAnchor.constraint(equalToConstant: 216).isActive = true
    picker.setContentHuggingPriority(.required, for: .vertical)
    picker.setContentCompressionResistancePriority(.required, for: .vertical)
    picker.setContentHuggingPriority(.defaultLow, for: .horizontal)
    picker.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
}
