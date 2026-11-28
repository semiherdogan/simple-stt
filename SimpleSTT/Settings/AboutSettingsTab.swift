import AppKit
import SwiftUI

enum AboutContent {
    static let appName = "SimpleSTT"
    static let tagline = "A small macOS menu bar app for dictation."
    static let licenseCaption = "Free and open source under the MIT License. No account, no telemetry."
    static let repositoryLinkTitle = "View on GitHub"
    static let issuesLinkTitle = "Report an Issue"
    static let versionPrefix = "Version"
    static let issuesPathComponent = "issues"
    static let repositoryURL = URL(string: "https://github.com/semiherdogan/simple-stt")!
    static let issuesURL = repositoryURL.appending(path: issuesPathComponent)
    static let versionInfoKey = "CFBundleShortVersionString"
    static let buildInfoKey = "CFBundleVersion"
    static let iconSize: CGFloat = 96
    static let contentSpacing: CGFloat = 8
    static let linkSpacing: CGFloat = 16
    static let verticalPadding: CGFloat = 24
    static let captionHorizontalPadding: CGFloat = 32

    static func versionLine(version: String?, build: String?) -> String {
        let version = nonEmpty(version)
        let build = nonEmpty(build)
        switch (version, build) {
        case let (version?, build?): return "\(versionPrefix) \(version) (\(build))"
        case let (version?, nil): return "\(versionPrefix) \(version)"
        default: return ""
        }
    }

    static func bundleVersionLine(_ bundle: Bundle = .main) -> String {
        versionLine(
            version: bundle.object(forInfoDictionaryKey: versionInfoKey) as? String,
            build: bundle.object(forInfoDictionaryKey: buildInfoKey) as? String
        )
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let value, !value.isEmpty else { return nil }
        return value
    }
}

struct AboutSettingsTab: View {
    var body: some View {
        let versionLine = AboutContent.bundleVersionLine()
        VStack(spacing: AboutContent.contentSpacing) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .scaledToFit()
                .frame(width: AboutContent.iconSize, height: AboutContent.iconSize)
            Text(AboutContent.appName)
                .font(.title)
                .bold()
            if !versionLine.isEmpty {
                Text(versionLine)
                    .foregroundStyle(.secondary)
            }
            Text(AboutContent.tagline)
            HStack(spacing: AboutContent.linkSpacing) {
                Link(AboutContent.repositoryLinkTitle, destination: AboutContent.repositoryURL)
                Link(AboutContent.issuesLinkTitle, destination: AboutContent.issuesURL)
            }
            Text(AboutContent.licenseCaption)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, AboutContent.captionHorizontalPadding)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, AboutContent.verticalPadding)
        .frame(width: SettingsView.formWidth)
    }
}
