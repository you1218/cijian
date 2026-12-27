import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct LoginView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var language: LanguageStore
    @EnvironmentObject private var appearance: AppearanceStore
    @State private var username = ""
    @State private var selectedAccountName = ""
    @State private var creatingAccount = false
    @State private var showingAccountPicker = false
    @State private var pickerSelection = ""
    @State private var showingExport = false
    @FocusState private var nameFieldFocused: Bool
    @State private var showingImport = false
    @State private var backupAccounts: [String] = []
    @State private var selectedBackupAccounts: Set<String> = []
    @State private var importingBackup = false
    @State private var exportingBackup = false
    @State private var pendingBackupURL: URL?
    @State private var exportDocument: BackupFileDocument?
    @State private var exportTempURL: URL?
    @State private var errorText: String?
    @State private var importSheetError: String?
    @State private var appearanceExpanded = false

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                ScrollView {
                    VStack(spacing: 28) {
                        header
                        languagePicker
                        accountSection
                        backupSection
                        DocumentLinks(documents: [.privacy, .terms])
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 28)
                    .padding(.vertical, 24)
                    .frame(minHeight: proxy.size.height)
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color(.systemGroupedBackground), for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    loginAppearanceControl
                }
            }
            .overlay {
                if appearanceExpanded {
                    Color.clear
                        .contentShape(Rectangle())
                        .ignoresSafeArea()
                        .onTapGesture {
                            appearanceExpanded = false
                        }
                }
            }
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .onAppear {
            model.refreshAccounts()
            syncAccountSelection()
        }
        .onChange(of: model.accounts) { _, _ in
            syncAccountSelection()
        }
        .sheet(isPresented: $showingAccountPicker) {
            accountWheelSheet
        }
        .fileImporter(isPresented: $importingBackup, allowedContentTypes: [.data, .zip, backupType]) { result in
            handleBackupImport(result)
        }
        .fileExporter(
            isPresented: $exportingBackup,
            document: exportDocument,
            contentType: backupType,
            defaultFilename: L10n.t("词笺备份", "Cijian Backup")
        ) { _ in
            model.collectionService.discardImportedCopy(exportTempURL)
            exportTempURL = nil
            exportDocument = nil
        }
        .onChange(of: showingImport) { _, showing in
            if !showing {
                model.collectionService.discardImportedCopy(pendingBackupURL)
                pendingBackupURL = nil
            }
        }
        .sheet(isPresented: $showingExport) {
            accountPickerSheet(
                title: L10n.t("导出账号", "Export accounts"),
                names: model.accounts.map(\.displayName),
                confirm: L10n.t("导出", "Export")
            ) {
                exportSelectedAccounts()
            }
        }
        .sheet(isPresented: $showingImport) {
            accountPickerSheet(
                title: L10n.t("导入账号", "Import accounts"),
                names: backupAccounts,
                confirm: L10n.t("导入", "Import")
            ) {
                importSelectedAccounts()
            }
        }
    }

    private var loginAppearanceControl: some View {
        HStack(spacing: 4) {
            if appearanceExpanded {
                ForEach(AppAppearance.allCases) { item in
                    Button {
                        appearance.select(item)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: item.symbolName)
                            if appearance.appearance == item {
                                Text(item.title)
                                    .font(.footnote.weight(.semibold))
                            }
                        }
                        .foregroundStyle(appearance.appearance == item ? Color.accentColor : Color.primary)
                        .padding(.horizontal, appearance.appearance == item ? 8 : 6)
                        .padding(.vertical, 6)
                        .background(
                            appearance.appearance == item ? Color.accentColor.opacity(0.14) : Color.clear,
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.title)
                    .accessibilityAddTraits(appearance.appearance == item ? .isSelected : [])
                }
            } else {
                Button {
                    appearanceExpanded = true
                } label: {
                    Image(systemName: appearance.appearance.symbolName)
                }
                .accessibilityLabel(L10n.t("外观", "Appearance"))
                .accessibilityValue(appearance.appearance.title)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var header: some View {
        VStack(spacing: 14) {
            Image("AppMark")
                .resizable()
                .scaledToFit()
                .frame(width: 88, height: 88)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .shadow(color: .black.opacity(0.08), radius: 10, y: 4)
                .accessibilityHidden(true)

            Text(L10n.t("词笺", "CIJIAN"))
                .font(.title.weight(.semibold))
                .tracking(language.language == .english ? 3 : 0)

            Text(L10n.t("选择或新建一个本机账号，就可以开始背。", "Choose or create a local account to start studying."))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }

    private var languagePicker: some View {
        Picker(L10n.t("语言", "Language"), selection: Binding(
            get: { language.language },
            set: { language.select($0) }
        )) {
            ForEach(AppLanguage.allCases) { item in
                Text(item.nativeName).tag(item)
            }
        }
        .pickerStyle(.segmented)
        .frame(maxWidth: 360)
    }

    private var accountSection: some View {
        VStack(spacing: 12) {
            Text(L10n.t("本机账号", "Account on this device"))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)

            accountEntryRow
                .frame(height: 48)

            if let error = errorText ?? model.errorText {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }

            Button {
                model.login(username: activeAccountName)
            } label: {
                Text(L10n.t("进入", "Continue"))
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
            .glassActionButton(prominent: true)
            .disabled(activeAccountName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .padding(.top, 4)

            Text(L10n.t("账号只用来分开本机数据，不需要密码。", "Accounts only separate data on this device. No password is required."))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: 360)
    }

    private var accountEntryRow: some View {
        HStack(spacing: 10) {
            if showsAccountPicker {
                Button {
                    pickerSelection = selectedAccountName
                    showingAccountPicker = true
                } label: {
                    HStack {
                        Text(selectedAccountName.isEmpty ? L10n.t("选择账号", "Choose account") : selectedAccountName)
                            .foregroundStyle(selectedAccountName.isEmpty ? .secondary : .primary)
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 14)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.t("选择账号", "Choose account"))
                .accessibilityValue(selectedAccountName)

                accountSideButton(L10n.t("新建", "New")) {
                    creatingAccount = true
                    username = ""
                    nameFieldFocused = true
                }
            } else {
                TextField(L10n.t("账号名", "Account name"), text: $username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($nameFieldFocused)
                    .padding(.horizontal, 14)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))

                if !model.accounts.isEmpty {
                    accountSideButton(L10n.t("已有账号", "Existing")) {
                        creatingAccount = false
                        username = ""
                        nameFieldFocused = false
                        syncAccountSelection()
                    }
                }
            }
        }
    }

    private var accountWheelSheet: some View {
        VStack(spacing: 0) {
            HStack {
                Button(L10n.t("取消", "Cancel")) {
                    showingAccountPicker = false
                }
                Spacer()
                Text(L10n.t("选择账号", "Choose account"))
                    .font(.headline)
                Spacer()
                Button(L10n.t("完成", "Done")) {
                    selectedAccountName = pickerSelection
                    showingAccountPicker = false
                }
                .fontWeight(.semibold)
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 2)

            AccountWheelPicker(names: model.accounts.map(\.displayName), selection: $pickerSelection)
                .frame(maxWidth: .infinity)
                .frame(height: 216)
        }
        .presentationDetents([.height(286)])
        .presentationDragIndicator(.visible)
        .onAppear {
            if pickerSelection.isEmpty {
                pickerSelection = selectedAccountName.isEmpty ? (model.accounts.first?.displayName ?? "") : selectedAccountName
            }
        }
    }

    private func accountSideButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Color.accentColor)
            .padding(.horizontal, 12)
            .frame(minWidth: 64)
            .frame(maxHeight: .infinity)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
            .buttonStyle(.plain)
    }

    private var showsAccountPicker: Bool {
        !model.accounts.isEmpty && !creatingAccount
    }

    private var activeAccountName: String {
        showsAccountPicker ? selectedAccountName : username
    }

    private func syncAccountSelection() {
        if model.accounts.isEmpty {
            creatingAccount = false
            selectedAccountName = ""
            return
        }
        if creatingAccount { return }
        if model.accounts.contains(where: { $0.displayName == selectedAccountName }) {
            return
        }
        selectedAccountName = model.accounts.first?.displayName ?? ""
    }

    private var backupSection: some View {
        HStack(spacing: 12) {
            Button(L10n.t("导入备份", "Import backup")) {
                importingBackup = true
            }
            Button(L10n.t("导出备份", "Export backup")) {
                selectedBackupAccounts = Set(model.accounts.map(\.displayName))
                showingExport = true
            }
            .disabled(model.accounts.isEmpty)
        }
        .font(.subheadline)
    }

    private func accountPickerSheet(title: String, names: [String], confirm: String, action: @escaping () -> Void) -> some View {
        NavigationStack {
            List {
                if showingImport, let importSheetError {
                    Text(importSheetError)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
                ForEach(names, id: \.self) { name in
                    Button {
                        if selectedBackupAccounts.contains(name) {
                            selectedBackupAccounts.remove(name)
                        } else {
                            selectedBackupAccounts.insert(name)
                        }
                    } label: {
                        HStack {
                            Text(name).foregroundStyle(.primary)
                            Spacer()
                            if selectedBackupAccounts.contains(name) {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.t("取消", "Cancel")) {
                        showingExport = false
                        showingImport = false
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(confirm, action: action)
                        .disabled(selectedBackupAccounts.isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func exportSelectedAccounts() {
        do {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("cijian-backup-\(UUID().uuidString).cjbackup")
            exportTempURL = url
            try model.exportAccounts(Array(selectedBackupAccounts), to: url)
            exportDocument = BackupFileDocument(url: url)
            showingExport = false
            exportingBackup = true
        } catch {
            model.collectionService.discardImportedCopy(exportTempURL)
            exportTempURL = nil
            errorText = error.localizedDescription
        }
    }

    private func handleBackupImport(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            do {
                let localURL = try copyBackupToTemporaryFile(url)
                model.collectionService.discardImportedCopy(url)
                do {
                    pendingBackupURL = localURL
                    backupAccounts = try model.previewBackup(at: localURL)
                    selectedBackupAccounts = Set(backupAccounts)
                    importSheetError = nil
                    showingImport = true
                } catch {
                    model.collectionService.discardImportedCopy(localURL)
                    pendingBackupURL = nil
                    throw error
                }
            } catch {
                errorText = error.localizedDescription
            }
        case .failure(let error):
            errorText = error.localizedDescription
        }
    }

    private func importSelectedAccounts() {
        guard let pendingBackupURL else {
            importSheetError = L10n.t("读不出这份备份", "Couldn't read this backup")
            return
        }
        do {
            try model.importBackup(accounts: Array(selectedBackupAccounts), from: pendingBackupURL)
            importSheetError = nil
            showingImport = false
        } catch {
            importSheetError = error.localizedDescription
        }
    }

    private func copyBackupToTemporaryFile(_ url: URL) throws -> URL {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed { url.stopAccessingSecurityScopedResource() }
        }
        let destination = FileManager.default.temporaryDirectory.appendingPathComponent("cijian-import-backup-\(UUID().uuidString).cjbackup")
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.copyItem(at: url, to: destination)
        return destination
    }
}

private struct AccountWheelPicker: UIViewRepresentable {
    let names: [String]
    @Binding var selection: String

    func makeCoordinator() -> Coordinator {
        Coordinator(names: names, selection: $selection)
    }

    func makeUIView(context: Context) -> UIPickerView {
        let picker = UIPickerView()
        picker.dataSource = context.coordinator
        picker.delegate = context.coordinator
        picker.translatesAutoresizingMaskIntoConstraints = false
        picker.heightAnchor.constraint(equalToConstant: 216).isActive = true
        picker.setContentHuggingPriority(.required, for: .vertical)
        picker.setContentCompressionResistancePriority(.required, for: .vertical)
        picker.setContentHuggingPriority(.defaultLow, for: .horizontal)
        picker.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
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

private var backupType: UTType {
    UTType(filenameExtension: "cjbackup") ?? .data
}

struct BackupFileDocument: FileDocument {
    static var readableContentTypes: [UTType] { [backupType, .data] }
    var data: Data

    init(url: URL) {
        data = (try? Data(contentsOf: url)) ?? Data()
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
