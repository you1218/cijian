import Foundation
import UIKit

enum ProfileAvatar: Equatable {
    case preset(String)
    case photo
}

enum ProfileStore {
    static let presets: [PresetAvatar] = [
        PresetAvatar(id: "peach", name: "蜜桃", body: UIColor(red: 1.00, green: 0.72, blue: 0.62, alpha: 1), blush: UIColor(red: 0.96, green: 0.48, blue: 0.50, alpha: 1), accent: UIColor(red: 0.98, green: 0.86, blue: 0.55, alpha: 1), feature: .leaf),
        PresetAvatar(id: "mint", name: "薄荷", body: UIColor(red: 0.62, green: 0.86, blue: 0.76, alpha: 1), blush: UIColor(red: 0.95, green: 0.62, blue: 0.62, alpha: 1), accent: UIColor(red: 0.42, green: 0.70, blue: 0.62, alpha: 1), feature: .sprout),
        PresetAvatar(id: "lilac", name: "芋圆", body: UIColor(red: 0.78, green: 0.70, blue: 0.94, alpha: 1), blush: UIColor(red: 0.90, green: 0.58, blue: 0.72, alpha: 1), accent: UIColor(red: 0.62, green: 0.52, blue: 0.86, alpha: 1), feature: .ears),
        PresetAvatar(id: "butter", name: "奶黄", body: UIColor(red: 0.99, green: 0.86, blue: 0.52, alpha: 1), blush: UIColor(red: 0.96, green: 0.62, blue: 0.48, alpha: 1), accent: UIColor(red: 0.92, green: 0.70, blue: 0.28, alpha: 1), feature: .tuft),
        PresetAvatar(id: "sky", name: "晴空", body: UIColor(red: 0.62, green: 0.80, blue: 0.96, alpha: 1), blush: UIColor(red: 0.95, green: 0.64, blue: 0.70, alpha: 1), accent: UIColor(red: 0.40, green: 0.62, blue: 0.88, alpha: 1), feature: .cloud),
        PresetAvatar(id: "cocoa", name: "可可", body: UIColor(red: 0.78, green: 0.62, blue: 0.50, alpha: 1), blush: UIColor(red: 0.90, green: 0.52, blue: 0.48, alpha: 1), accent: UIColor(red: 0.56, green: 0.38, blue: 0.30, alpha: 1), feature: .ears),
        PresetAvatar(id: "rose", name: "莓果", body: UIColor(red: 0.96, green: 0.68, blue: 0.76, alpha: 1), blush: UIColor(red: 0.90, green: 0.42, blue: 0.54, alpha: 1), accent: UIColor(red: 0.82, green: 0.36, blue: 0.50, alpha: 1), feature: .bow),
        PresetAvatar(id: "ink", name: "墨团", body: UIColor(red: 0.42, green: 0.46, blue: 0.56, alpha: 1), blush: UIColor(red: 0.86, green: 0.56, blue: 0.58, alpha: 1), accent: UIColor(red: 0.28, green: 0.32, blue: 0.42, alpha: 1), feature: .spark)
    ]

    static var current: ProfileAvatar {
        let prefs = AccountWorkspace.shared.loadPrefs()
        if prefs.usesPhotoAvatar, photoImage() != nil {
            return .photo
        }
        let preset = prefs.avatarPreset ?? presets[0].id
        return .preset(preset)
    }

    static func selectPreset(_ id: String) {
        AccountWorkspace.shared.updatePrefs {
            $0.avatarPreset = id
            $0.usesPhotoAvatar = false
        }
    }

    static func savePhoto(_ image: UIImage) throws {
        let cropped = squareCropped(image)
        guard let data = cropped.jpegData(compressionQuality: 0.86) else {
            throw AppError.message(L10n.t("这张照片没法用作头像", "This photo can't be used as an avatar"))
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: photoURL, options: .atomic)
        AccountWorkspace.shared.updatePrefs { $0.usesPhotoAvatar = true }
    }

    static func photoImage() -> UIImage? {
        guard let data = try? Data(contentsOf: photoURL) else { return nil }
        return UIImage(data: data)
    }

    static func preset(for id: String) -> PresetAvatar {
        presets.first(where: { $0.id == id }) ?? presets[0]
    }

    private static var folder: URL {
        AccountWorkspace.shared.activeRoot ?? AccountWorkspace.shared.appRoot
    }

    private static var photoURL: URL {
        folder.appendingPathComponent("avatar.jpg")
    }

    private static func squareCropped(_ image: UIImage) -> UIImage {
        let size = min(image.size.width, image.size.height)
        let origin = CGPoint(x: (image.size.width - size) / 2, y: (image.size.height - size) / 2)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 512, height: 512), format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(x: -origin.x * 512 / size, y: -origin.y * 512 / size, width: image.size.width * 512 / size, height: image.size.height * 512 / size))
        }
    }
}

struct PresetAvatar: Identifiable {
    enum Feature {
        case leaf, sprout, ears, tuft, cloud, bow, spark
    }

    var id: String
    var name: String
    var body: UIColor
    var blush: UIColor
    var accent: UIColor
    var feature: Feature

    var localizedName: String {
        switch id {
        case "peach": return L10n.t("蜜桃", "Peach")
        case "mint": return L10n.t("薄荷", "Mint")
        case "lilac": return L10n.t("芋圆", "Taro")
        case "butter": return L10n.t("奶黄", "Butter")
        case "sky": return L10n.t("晴空", "Sky")
        case "cocoa": return L10n.t("可可", "Cocoa")
        case "rose": return L10n.t("莓果", "Berry")
        case "ink": return L10n.t("墨团", "Ink")
        default: return name
        }
    }
}
