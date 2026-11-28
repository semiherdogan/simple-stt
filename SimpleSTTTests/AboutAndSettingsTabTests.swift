import Foundation
import Testing
@testable import SimpleSTT

private let sampleVersion = "0.1.0"
private let sampleBuild = "1"
private let emptyValue = ""

struct VersionLineTests {
    @Test func bothValuesGiveVersionAndBuild() {
        #expect(AboutContent.versionLine(version: sampleVersion, build: sampleBuild) == "Version 0.1.0 (1)")
    }

    @Test func versionOnlyOmitsBuild() {
        #expect(AboutContent.versionLine(version: sampleVersion, build: nil) == "Version 0.1.0")
    }

    @Test func buildOnlyGivesEmptyString() {
        #expect(AboutContent.versionLine(version: nil, build: sampleBuild).isEmpty)
    }

    @Test func neitherGivesEmptyString() {
        #expect(AboutContent.versionLine(version: nil, build: nil).isEmpty)
    }

    @Test func emptyStringsAreTreatedAsMissing() {
        #expect(AboutContent.versionLine(version: emptyValue, build: emptyValue).isEmpty)
        #expect(AboutContent.versionLine(version: sampleVersion, build: emptyValue) == "Version 0.1.0")
    }
}

struct SettingsTabTests {
    @Test func casesAreInSpecifiedOrder() {
        #expect(SettingsTab.allCases == [.general, .transcription, .shortcuts, .about])
    }

    @Test func titlesMatchSpec() {
        #expect(SettingsTab.allCases.map(\.title) == ["General", "Transcription", "Shortcuts", "About"])
    }

    @Test func everyCaseHasNonEmptySymbol() {
        for tab in SettingsTab.allCases {
            #expect(!tab.symbolName.isEmpty)
        }
    }
}

struct AboutURLTests {
    @Test func issuesURLIsDerivedFromRepositoryURL() {
        let repository = AboutContent.repositoryURL
        let issues = AboutContent.issuesURL
        #expect(issues == repository.appending(path: AboutContent.issuesPathComponent))
    }
}
