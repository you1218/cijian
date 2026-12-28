import PhotosUI
import SwiftUI

struct ProfileView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var pickingAvatar = false
    @State private var confirmingLogout = false
    @State private var confirmingClear = false
    @State private var confirmingDeleteAccount = false
    @State private var clearAccountData = false
    @State private var dashboard: StatsDashboard?
    @State private var selectedDay: StatsDayPoint?
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    profileHeader
                    VStack(alignment: .leading, spacing: 12) {
                        if let dashboard {
                            NavigationLink {
                                StatsView()
                                    .environmentObject(model)
                            } label: {
                                StatsTodayCard(
                                    today: dashboard.today,
                                    compact: true,
                                    hintTitle: L10n.t("今天", "Today"),
                                    hintMessage: StatsCopy.todayHint,
                                    showsDisclosure: true
                                )
                            }
                            .buttonStyle(.plain)
                            heatmapCard(dashboard)
                        } else if let errorText {
                            Text(errorText)
                                .font(.footnote)
                                .foregroundStyle(.red)
                        } else if !model.collectionReady {
                            ProgressView(L10n.t("词库还在准备…", "Preparing the collection…"))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 24)
                        } else {
                            ProgressView(L10n.t("正在统计…", "Calculating…"))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 24)
                        }
                        accountActions
                    }
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(L10n.t("我的", "Profile"))
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarBackButtonHidden(true)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "house")
                            .font(.system(size: 15, weight: .regular))
                    }
                    .accessibilityLabel(L10n.t("返回主页", "Back to home"))
                }
            }
            .sheet(isPresented: $pickingAvatar) {
                AvatarPickerView()
                    .environmentObject(model)
            }
            .sheet(isPresented: Binding(
                get: { selectedDay != nil },
                set: { if !$0 { selectedDay = nil } }
            )) {
                StatsDayInspector(
                    points: dashboard?.heatmap ?? [],
                    today: dashboard?.heatmap.last?.day ?? 0,
                    selected: $selectedDay
                )
            }
            .onAppear(perform: reload)
            .onChange(of: model.decks.count) { _, _ in reload() }
            .onChange(of: model.collectionReady) { _, _ in reload() }
            .onChange(of: model.studyDayStamp) { _, _ in reload() }
        }
        .overlay {
            if confirmingLogout {
                logoutConfirmOverlay
            }
        }
        .alert(L10n.t("注销这个账号？", "Delete this account?"), isPresented: $confirmingDeleteAccount) {
            Button(L10n.t("注销账号", "Delete Account"), role: .destructive) {
                model.logout(clearAccountData: true)
                dismiss()
            }
            Button(L10n.t("取消", "Cancel"), role: .cancel) {}
        } message: {
            Text(L10n.t(
                "注销后，这台设备上这个账号的词库、媒体、头像和学习记录都会被清除，并且不能撤销。其他账号和界面语言不受影响。",
                "After deletion, this account's decks, media, avatar, and study records on this device are cleared and can't be restored. Other accounts and the language setting stay."
            ))
        }
        .alert(L10n.t("清除本账号的本地数据？", "Clear this account's local data?"), isPresented: $confirmingClear) {
            Button(L10n.t("确认清除", "Clear"), role: .destructive) {
                clearAccountData = true
            }
            Button(L10n.t("取消", "Cancel"), role: .cancel) {
                clearAccountData = false
            }
        } message: {
            Text(clearLogoutWarning)
        }
    }

    private var logoutConfirmOverlay: some View {
        ZStack {
            Color.black.opacity(0.28)
                .ignoresSafeArea()
                .onTapGesture {
                    confirmingLogout = false
                    clearAccountData = false
                }

            VStack(alignment: .leading, spacing: 16) {
                Text(L10n.t("确认退出登录？", "Confirm sign out?"))
                    .font(.headline)
                    .frame(maxWidth: .infinity)

                Text(L10n.t("退出登录后需要重新进入账号。本账号的本地数据会留在这台设备上，其他账号看不到。", "You'll need to sign in again. This account's local data stays on this device, and other accounts cannot see it."))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)

                Toggle(isOn: Binding(
                    get: { clearAccountData },
                    set: { newValue in
                        if newValue {
                            confirmingClear = true
                        } else {
                            clearAccountData = false
                        }
                    }
                )) {
                    Text(L10n.t("清除本账号的本地数据", "Clear this account's local data"))
                }

                if clearAccountData {
                    Text(clearLogoutWarning)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }

                VStack(spacing: 10) {
                    Button(role: .destructive) {
                        model.logout(clearAccountData: clearAccountData)
                        confirmingLogout = false
                        dismiss()
                    } label: {
                        Text(clearAccountData ? L10n.t("清除并退出登录", "Clear and Sign Out") : L10n.t("退出登录", "Sign Out"))
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .glassActionButton()
                    .tint(.red)

                    Button {
                        confirmingLogout = false
                        clearAccountData = false
                    } label: {
                        Text(L10n.t("取消", "Cancel"))
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .glassActionButton()
                }
            }
            .padding(20)
            .frame(maxWidth: 320)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .padding(.horizontal, 28)
        }
    }

    private var accountActions: some View {
        VStack(spacing: 14) {
            Button {
                clearAccountData = false
                confirmingLogout = true
            } label: {
                Text(L10n.t("退出登录", "Sign Out"))
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .glassActionButton()

            Button(role: .destructive) {
                confirmingDeleteAccount = true
            } label: {
                Text(L10n.t("注销账号", "Delete Account"))
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityHint(L10n.t("危险操作，点按后会先确认", "Dangerous action. Confirmation comes first"))
        }
        .padding(.top, 12)
    }

    private var profileHeader: some View {
        VStack(spacing: 10) {
            Button {
                pickingAvatar = true
            } label: {
                ZStack(alignment: .bottomTrailing) {
                    AvatarView(size: 84, revision: model.avatarRevision)
                    Image(systemName: "pencil.circle.fill")
                        .font(.title3)
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Color.accentColor)
                }
            }
            .buttonStyle(.plain)
            Text(model.username.isEmpty ? L10n.t("未登录", "Not signed in") : model.username)
                .font(.title3.weight(.semibold))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    private func heatmapCard(_ dashboard: StatsDashboard) -> some View {
        StatsSectionCard(
            title: L10n.t("日程", "Calendar"),
            hintTitle: L10n.t("日程", "Calendar"),
            hintMessage: StatsCopy.heatmapHint
        ) {
            StatsHeatmapView(
                points: dashboard.heatmap,
                today: dashboard.heatmap.last?.day ?? 0,
                selectedDay: selectedDay?.day
            ) { day in
                selectedDay = day
            }
        }
    }

    private var clearLogoutWarning: String {
        return L10n.t(
            "这会清除本账号在这台设备上的词库、媒体、头像和学习记录。其他账号和界面语言不会受影响。此操作不能撤销。",
            "This clears this account's decks, media, avatar, and study records on this device. Other accounts and the language setting stay. This can't be undone."
        )
    }

    private func reload() {
        guard model.collectionReady else {
            dashboard = nil
            errorText = nil
            return
        }
        do {
            dashboard = try model.withCollection { try $0.statsDashboard(scope: .all) }
            if let selectedDay {
                self.selectedDay = dashboard?.heatmap.first(where: { $0.day == selectedDay.day }) ?? selectedDay
            }
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }
}

private struct AvatarPickerView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var pickerItem: PhotosPickerItem?
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    PhotosPicker(selection: $pickerItem, matching: .images) {
                        Label(L10n.t("从相册选择照片", "Choose a photo"), systemImage: "photo")
                            .frame(maxWidth: .infinity)
                    }
                    .glassActionButton(prominent: true)

                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16), count: 4), spacing: 16) {
                        ForEach(ProfileStore.presets) { preset in
                            Button {
                                ProfileStore.selectPreset(preset.id)
                                model.bumpAvatar()
                                dismiss()
                            } label: {
                                VStack(spacing: 8) {
                                    PresetAvatarView(preset: preset)
                                        .frame(width: 64, height: 64)
                                        .clipShape(Circle())
                                    Text(preset.localizedName)
                                        .font(.caption)
                                        .foregroundStyle(.primary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if let errorText {
                        Text(errorText)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
                .padding(20)
            }
            .navigationTitle(L10n.t("设置头像", "Avatar"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.t("取消", "Cancel")) { dismiss() }
                }
            }
            .onChange(of: pickerItem) { _, item in
                guard let item else { return }
                Task { await loadPhoto(item) }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func loadPhoto(_ item: PhotosPickerItem) async {
        do {
            guard let data = try await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
                errorText = L10n.t("读不出这张照片", "Couldn't read this photo")
                return
            }
            try ProfileStore.savePhoto(image)
            model.bumpAvatar()
            dismiss()
        } catch {
            errorText = error.localizedDescription
        }
    }
}

extension View {
    /// Matches the glass toolbar buttons used by Cancel and other bar actions.
    @ViewBuilder
    func glassActionButton(prominent: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            if prominent {
                buttonStyle(.glassProminent)
            } else {
                buttonStyle(.glass)
            }
        } else if prominent {
            buttonStyle(.borderedProminent)
        } else {
            buttonStyle(.bordered)
        }
    }
}
