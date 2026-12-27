import SwiftUI
import UIKit

struct NumberAdjuster: View {
    var title: String
    @Binding var value: Int
    var range: ClosedRange<Int>
    var onCommit: (() -> Void)? = nil

    @State private var editing = false
    @State private var draft = ""
    @State private var showingWheel = false
    @State private var wheelValue = 0
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
            Spacer()
            if editing {
                TextField(L10n.t("张", "cards"), text: $draft)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .font(.body.monospacedDigit().weight(.semibold))
                    .frame(minWidth: 72)
                    .focused($focused)
                    .onSubmit(commitDraft)
            } else {
                Text("\(value)")
                    .font(.body.monospacedDigit().weight(.semibold))
                    .frame(minWidth: 44, minHeight: 32, alignment: .trailing)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: beginEditing)
                Button {
                    wheelValue = value
                    showingWheel = true
                } label: {
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 32)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(L10n.t("滚动选择\(title)", "Scroll to choose \(title)"))
            }
            Text(L10n.t("张", "cards"))
                .foregroundStyle(.secondary)
        }
        .toolbar {
            if editing {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button(L10n.t("完成", "Done")) { commitDraft() }
                }
            }
        }
        .sheet(isPresented: $showingWheel) {
            NavigationStack {
                VStack(spacing: 0) {
                    NumberWheelPicker(range: range, value: $wheelValue)
                        .frame(maxWidth: .infinity)
                        .frame(height: 216)
                    Spacer(minLength: 0)
                }
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L10n.t("取消", "Cancel")) { showingWheel = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L10n.t("完成", "Done")) { applyWheel() }
                    }
                }
            }
            .presentationDetents([.height(320)])
            .presentationDragIndicator(.visible)
        }
        .onChange(of: focused) { _, isFocused in
            if editing, !isFocused {
                commitDraft()
            }
        }
        .onDisappear {
            if editing { commitDraft() }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
        .accessibilityValue(L10n.cards(value))
    }

    private func beginEditing() {
        draft = "\(value)"
        editing = true
        focused = true
    }

    private func commitDraft() {
        let previous = value
        let parsed = Int(draft.filter(\.isNumber)) ?? value
        value = clamp(parsed)
        editing = false
        focused = false
        if value != previous { onCommit?() }
    }

    private func applyWheel() {
        let previous = value
        value = clamp(wheelValue)
        showingWheel = false
        if value != previous { onCommit?() }
    }

    private func clamp(_ number: Int) -> Int {
        min(max(number, range.lowerBound), range.upperBound)
    }
}

private struct NumberWheelPicker: UIViewRepresentable {
    let range: ClosedRange<Int>
    @Binding var value: Int

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> UIPickerView {
        let picker = UIPickerView()
        picker.dataSource = context.coordinator
        picker.delegate = context.coordinator
        picker.selectRow(row(for: value), inComponent: 0, animated: false)
        return picker
    }

    func updateUIView(_ picker: UIPickerView, context: Context) {
        context.coordinator.parent = self
        let selected = row(for: value)
        if picker.selectedRow(inComponent: 0) != selected {
            picker.selectRow(selected, inComponent: 0, animated: false)
        }
    }

    private func row(for value: Int) -> Int {
        min(max(value, range.lowerBound), range.upperBound) - range.lowerBound
    }

    final class Coordinator: NSObject, UIPickerViewDataSource, UIPickerViewDelegate {
        var parent: NumberWheelPicker

        init(_ parent: NumberWheelPicker) {
            self.parent = parent
        }

        func numberOfComponents(in pickerView: UIPickerView) -> Int { 1 }

        func pickerView(_ pickerView: UIPickerView, numberOfRowsInComponent component: Int) -> Int {
            parent.range.upperBound - parent.range.lowerBound + 1
        }

        func pickerView(_ pickerView: UIPickerView, titleForRow row: Int, forComponent component: Int) -> String? {
            "\(parent.range.lowerBound + row)"
        }

        func pickerView(_ pickerView: UIPickerView, didSelectRow row: Int, inComponent component: Int) {
            parent.value = parent.range.lowerBound + row
        }
    }
}
