import SwiftUI

struct AvatarView: View {
    var size: CGFloat = 36
    var revision: Int = 0

    var body: some View {
        Group {
            switch ProfileStore.current {
            case .photo:
                if let image = ProfileStore.photoImage() {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    PresetAvatarView(preset: ProfileStore.presets[0])
                }
            case .preset(let id):
                PresetAvatarView(preset: ProfileStore.preset(for: id))
            }
        }
        .id(revision)
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(.white.opacity(0.7), lineWidth: size > 48 ? 3 : 1))
        .shadow(color: .black.opacity(0.08), radius: size > 48 ? 8 : 2, y: 1)
    }
}

struct PresetAvatarView: View {
    let preset: PresetAvatar

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Color(preset.body).opacity(0.95), Color(preset.body)],
                            center: .topLeading,
                            startRadius: 4,
                            endRadius: side
                        )
                    )
                feature(side: side)
                face(side: side)
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }

    @ViewBuilder
    private func feature(side: CGFloat) -> some View {
        switch preset.feature {
        case .leaf:
            Capsule()
                .fill(Color(preset.accent))
                .frame(width: side * 0.18, height: side * 0.28)
                .rotationEffect(.degrees(-28))
                .offset(x: side * 0.16, y: -side * 0.38)
        case .sprout:
            HStack(spacing: side * 0.02) {
                Capsule().fill(Color(preset.accent)).frame(width: side * 0.12, height: side * 0.22).rotationEffect(.degrees(-24))
                Capsule().fill(Color(preset.accent)).frame(width: side * 0.12, height: side * 0.22).rotationEffect(.degrees(24))
            }
            .offset(y: -side * 0.38)
        case .ears:
            HStack(spacing: side * 0.34) {
                Circle().fill(Color(preset.accent)).frame(width: side * 0.28, height: side * 0.28)
                Circle().fill(Color(preset.accent)).frame(width: side * 0.28, height: side * 0.28)
            }
            .offset(y: -side * 0.30)
        case .tuft:
            Capsule()
                .fill(Color(preset.accent))
                .frame(width: side * 0.16, height: side * 0.24)
                .offset(y: -side * 0.40)
        case .cloud:
            HStack(spacing: -side * 0.06) {
                Circle().fill(.white.opacity(0.85)).frame(width: side * 0.18)
                Circle().fill(.white.opacity(0.9)).frame(width: side * 0.24)
                Circle().fill(.white.opacity(0.85)).frame(width: side * 0.16)
            }
            .offset(y: -side * 0.34)
        case .bow:
            HStack(spacing: -side * 0.04) {
                Capsule().fill(Color(preset.accent)).frame(width: side * 0.18, height: side * 0.12)
                Circle().fill(Color(preset.accent)).frame(width: side * 0.10)
                Capsule().fill(Color(preset.accent)).frame(width: side * 0.18, height: side * 0.12)
            }
            .offset(y: -side * 0.36)
        case .spark:
            Image(systemName: "sparkle")
                .font(.system(size: side * 0.18, weight: .bold))
                .foregroundStyle(Color(preset.accent).opacity(0.95))
                .offset(x: side * 0.22, y: -side * 0.28)
        }
    }

    private func face(side: CGFloat) -> some View {
        VStack(spacing: side * 0.08) {
            HStack(spacing: side * 0.18) {
                eye(side: side)
                eye(side: side)
            }
            Capsule()
                .fill(Color.black.opacity(0.55))
                .frame(width: side * 0.16, height: side * 0.045)
        }
        .offset(y: side * 0.04)
        .overlay(alignment: .center) {
            HStack(spacing: side * 0.34) {
                Circle().fill(Color(preset.blush).opacity(0.55)).frame(width: side * 0.12, height: side * 0.08)
                Circle().fill(Color(preset.blush).opacity(0.55)).frame(width: side * 0.12, height: side * 0.08)
            }
            .offset(y: side * 0.10)
        }
    }

    private func eye(side: CGFloat) -> some View {
        ZStack {
            Capsule()
                .fill(Color.black.opacity(0.78))
                .frame(width: side * 0.09, height: side * 0.13)
            Circle()
                .fill(.white)
                .frame(width: side * 0.035)
                .offset(x: side * 0.015, y: -side * 0.025)
        }
    }
}
