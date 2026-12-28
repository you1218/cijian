import SwiftUI
import UIKit

enum AppDocument: String, Identifiable {
    case guide
    case privacy
    case terms

    var id: String { rawValue }

    var title: String {
        switch self {
        case .guide: return L10n.t("功能手册", "User Guide")
        case .privacy: return L10n.t("隐私说明", "Privacy Notice")
        case .terms: return L10n.t("使用须知", "Terms of Use")
        }
    }

    fileprivate var resourceName: String {
        let english = LanguageStore.current == .english
        switch self {
        case .guide: return english ? "User-Guide" : "功能手册"
        case .privacy: return english ? "Privacy" : "隐私说明"
        case .terms: return english ? "Terms" : "使用须知"
        }
    }

    fileprivate var subdirectory: String {
        LanguageStore.current == .english ? "en" : "zh"
    }
}

struct DocumentView: View {
    @EnvironmentObject private var language: LanguageStore
    let document: AppDocument

    var body: some View {
        let loaded = loadDocument()
        let lines = loaded.text.components(separatedBy: .newlines)
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    documentLine(line, directory: loaded.directory)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(document.title)
        .navigationBarTitleDisplayMode(.inline)
        .id(language.language)
    }

    private func loadDocument() -> (text: String, directory: URL?) {
        let url = Bundle.main.url(
            forResource: document.resourceName,
            withExtension: "md",
            subdirectory: "docs/\(document.subdirectory)"
        ) ?? Bundle.main.url(forResource: document.resourceName, withExtension: "md")
        guard let url, let text = try? String(contentsOf: url, encoding: .utf8) else {
            return (L10n.t("这份说明暂时打不开。", "This document can't be opened right now."), nil)
        }
        return (text, url.deletingLastPathComponent())
    }

    @ViewBuilder
    private func documentLine(_ line: String, directory: URL?) -> some View {
        if line.hasPrefix("# ") {
            Text(String(line.dropFirst(2)))
                .font(.title2.weight(.bold))
                .padding(.bottom, 4)
        } else if line.hasPrefix("## ") {
            Text(String(line.dropFirst(3)))
                .font(.headline)
                .padding(.top, 8)
        } else if let image = documentImage(from: line, directory: directory) {
            documentImageView(image)
        } else if line.hasPrefix("- ") {
            Text("• \(line.dropFirst(2))")
                .font(.body)
        } else if line.range(of: #"^\d+\. "#, options: .regularExpression) != nil {
            Text(line)
                .font(.body)
        } else if line.isEmpty {
            Color.clear.frame(height: 2)
        } else {
            Text(line)
                .font(.body)
        }
    }

    private func documentImage(from line: String, directory: URL?) -> (alt: String, image: UIImage)? {
        guard let match = line.range(of: #"^!\[([^\]]*)\]\(([^)]+)\)$"#, options: .regularExpression) else {
            return nil
        }
        let body = String(line[match])
        guard body.hasPrefix("!["),
              let altEnd = body.firstIndex(of: "]"),
              let pathStart = body.range(of: "](")?.upperBound,
              let pathEnd = body.lastIndex(of: ")") else {
            return nil
        }
        let altStart = body.index(body.startIndex, offsetBy: 2)
        let alt = String(body[altStart..<altEnd])
        let relativePath = String(body[pathStart..<pathEnd])
        guard !relativePath.contains(".."),
              let directory else {
            return nil
        }
        let imageURL = directory.appendingPathComponent(relativePath)
        guard let image = UIImage(contentsOfFile: imageURL.path) else {
            return nil
        }
        return (alt, image)
    }

    @ViewBuilder
    private func documentImageView(_ item: (alt: String, image: UIImage)) -> some View {
        Image(uiImage: item.image)
            .resizable()
            .scaledToFit()
            .frame(maxWidth: 280)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .accessibilityLabel(item.alt)
            .padding(.vertical, 4)
    }
}

struct DocumentLinks: View {
    @EnvironmentObject private var language: LanguageStore
    var documents: [AppDocument]

    var body: some View {
        HStack(spacing: 16) {
            ForEach(documents) { document in
                NavigationLink(document.title) {
                    DocumentView(document: document)
                }
            }
        }
        .font(.footnote)
        .id(language.language)
    }
}
