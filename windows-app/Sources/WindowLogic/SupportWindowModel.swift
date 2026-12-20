// Presentation model for UpdateChecker, AppLocalization (14 languages), CommunityDirectory,
// privacy-first ProblemReport export, and read-only N3Diagnostics — keeping GogglesSupport out of windows-app/ui.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesReceive
import GogglesSupport
import GogglesWindows
import Observation

public struct LanguageChoice: Equatable, Hashable, Sendable, CustomStringConvertible {
    public let code: String
    public let name: String
    public var description: String { name }

    public init(code: String, name: String) {
        self.code = code
        self.name = name
    }
}

public struct CommunityLinkItem: Equatable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let detail: String
    public let url: URL?
}

public struct CommunityContributorItem: Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let what: String
    public let url: URL?
}

@MainActor
@Observable
public final class SupportWindowModel {
    // MARK: - Localization (14 languages)
    public private(set) var languages: [LanguageChoice] = [LanguageChoice(code: "en", name: "English")]
    public private(set) var activeLanguageCode: String = "en"
    private var localization = AppLocalization(tables: [:])

    // MARK: - Update notice
    public private(set) var updateBannerLines: [String] = []
    public private(set) var isSafetyUpdate: Bool = false
    public private(set) var updateStatusText: String = ""

    // MARK: - Community directory
    public private(set) var communityAuthorLine: String = "Andrii Shramko — Author of Shramko Goggles Link"
    public private(set) var communityJoinItems: [CommunityLinkItem] = []
    public private(set) var communityPeople: [CommunityContributorItem] = []

    // MARK: - Problem report (groups 4 & 5 NEVER pre-ticked)
    public var includeRunLog = true
    public var includePCInfo = true
    public var includeGogglesState = true
    public var includeForegroundApp = false
    public var includeNoteAndContact = false
    public var reportNote = ""
    public var reportContact = ""
    public private(set) var reportPreviewText = ""
    public private(set) var reportSHA256 = ""
    public private(set) var reportExportStatus = ""

    // MARK: - Read-only N3 Diagnostics & 1.8.1 Firmware Gate
    public let n3ConsentText = N3Diagnostics.consentText
    public let n3ManualInstructions = N3Diagnostics.manualInstructions
    public var n3FirmwareInput = ""
    public var n3GateResult: String {
        guard !n3FirmwareInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return "" }
        let pic = N3Diagnostics.pictureGateRefusal(firmware: n3FirmwareInput) ?? "Allowed for experimental N3 picture."
        let analog = N3Diagnostics.analogOneButtonRefusal(firmware: n3FirmwareInput) ?? "Allowed for one-button N3 analog Try."
        return "Picture: \(pic)\nAnalog: \(analog)"
    }

    // MARK: - Goggles -> PC (1.8.1 beta)
    public let receiveConsentSummary = ReceiveConsent.summary

    private let appVersion: String
    private let environment: [String: String]

    public init(places: Places, preferredLanguage: String = "en") {
        self.appVersion = places.version
        self.environment = places.environment

        if let i18nDir = places.i18nFolder {
            let loaded = AppLocalization.load(from: i18nDir, preferredLanguage: preferredLanguage)
            self.localization = loaded
            self.activeLanguageCode = loaded.languageCode
            if !loaded.availableLanguages.isEmpty {
                self.languages = loaded.availableLanguages.map { LanguageChoice(code: $0.code, name: $0.displayName) }
            }
        }

        if let communityURL = places.communityJSON, let feed = try? CommunityDirectory.load(from: communityURL) {
            self.communityAuthorLine = "\(feed.author.name) (@\(feed.author.login)) — \(feed.author.about)"
            self.communityJoinItems = feed.join.enumerated().map { idx, item in
                CommunityLinkItem(
                    id: "\(idx)-\(item.action)",
                    title: item.action,
                    detail: item.how,
                    url: item.link.isEmpty ? nil : URL(string: item.link)
                )
            }
            self.communityPeople = feed.people.prefix(30).map { person in
                CommunityContributorItem(
                    id: person.login,
                    name: person.name,
                    what: person.what ?? "",
                    url: URL(string: person.url)
                )
            }
        }

        loadCachedUpdateNotice()
    }

    public static func isolatedForTests() -> SupportWindowModel {
        SupportWindowModel(places: Places(environment: [:], program: URL(fileURLWithPath: "/nonexistent/goggles-link")))
    }

    public func setLanguage(_ code: String) {
        localization = localization.switching(to: code)
        activeLanguageCode = localization.languageCode
    }

    public func t(_ key: String, fallback: String) -> String {
        localization.string(key, fallback: fallback)
    }

    public var currentLanguageChoice: LanguageChoice {
        languages.first { $0.code == activeLanguageCode } ?? LanguageChoice(code: "en", name: "English")
    }

    public func loadCachedUpdateNotice() {
        guard !UpdateChecker.isSwitchedOff(environment: environment) else { return }
        let url = UpdateChecker.defaultStateURL(environment: environment)
        var state = UpdateChecker.loadState(from: url)
        let decision = UpdateChecker.decide(feed: state.feed, state: &state, version: appVersion)
        updateBannerLines = decision.lines
        isSafetyUpdate = decision.isSafetyWarning
    }

    public func checkForUpdatesNow() {
        guard !UpdateChecker.isSwitchedOff(environment: environment) else {
            updateStatusText = "Update check is disabled."
            return
        }
        updateStatusText = "Checking..."
        let env = environment
        let version = appVersion
        let stateURL = UpdateChecker.defaultStateURL(environment: env)
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let status = UpdateChecker.checkOnce(stateURL: stateURL, force: true)
            var state = UpdateChecker.loadState(from: stateURL)
            let decision = UpdateChecker.decide(feed: state.feed, state: &state, version: version)
            try? UpdateChecker.saveState(state, to: stateURL)
            Task { @MainActor in
                guard let self else { return }
                self.updateBannerLines = decision.lines
                self.isSafetyUpdate = decision.isSafetyWarning
                self.updateStatusText = decision.lines.isEmpty
                    ? "Up to date (\(version), status: \(status))."
                    : "Update information loaded."
            }
        }
    }

    public func buildReportPreview(runLogLines: [String], pcSummary: String, gogglesSummary: String) {
        if includeNoteAndContact && !ProblemReportBuilder.isValidContact(reportContact) {
            reportExportStatus = "Please enter a valid e-mail address or leave it blank."
            return
        }
        var groups: Set<ReportGroup> = []
        if includeRunLog { groups.insert(.runLog) }
        if includePCInfo { groups.insert(.pcHardware) }
        if includeGogglesState { groups.insert(.gogglesState) }
        if includeForegroundApp { groups.insert(.foregroundApp) }
        if includeNoteAndContact { groups.insert(.userNote) }

        let preview = ProblemReportBuilder.buildPreview(
            input: ProblemReportInput(
                appVersion: appVersion,
                trigger: "user",
                includedGroups: groups,
                runLog: runLogLines.joined(separator: "\n"),
                pcSummary: pcSummary,
                gogglesSummary: gogglesSummary,
                note: reportNote,
                contactEmail: reportContact
            )
        )
        reportPreviewText = preview.text
        reportSHA256 = preview.sha256
        reportExportStatus = "Preview ready (\(preview.byteCount) bytes, SHA-256: \(preview.sha256.prefix(12))…)."
    }

    public func exportReportZip(runLogLines: [String], pcSummary: String, gogglesSummary: String) {
        buildReportPreview(runLogLines: runLogLines, pcSummary: pcSummary, gogglesSummary: gogglesSummary)
        guard !reportPreviewText.isEmpty else { return }
        let preview = ProblemReportPreview(
            text: reportPreviewText,
            sha256: reportSHA256,
            byteCount: Data(reportPreviewText.utf8).count
        )
        let folder: URL
        if let local = environment["LOCALAPPDATA"], !local.isEmpty {
            folder = URL(fileURLWithPath: local).appendingPathComponent("ShramkoGogglesLink/reports", isDirectory: true)
        } else {
            folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("ShramkoGogglesLink/reports", isDirectory: true)
        }
        let stamp = Int(Date().timeIntervalSince1970)
        let destination = folder.appendingPathComponent("goggles-report-\(stamp).zip")
        do {
            try ProblemReportBuilder.writeZipArchive(preview, to: destination)
            reportExportStatus = "Saved sanitized ZIP: \(destination.path)"
        } catch {
            reportExportStatus = "Could not save report ZIP: \(error.localizedDescription)"
        }
    }
}
