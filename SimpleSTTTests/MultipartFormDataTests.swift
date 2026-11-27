import Foundation
import Testing
@testable import SimpleSTT

struct MultipartFormDataTests {
    private static let boundary = "TestBoundary"

    private func makeForm() -> MultipartFormData {
        var form = MultipartFormData(boundary: Self.boundary)
        form.addField(name: "model", value: "whisper-1")
        form.setFile(name: "file", filename: "a.wav", mimeType: "audio/wav", data: Data("AB".utf8))
        return form
    }

    @Test func exactBytes() {
        let expected =
            "--TestBoundary\r\n"
            + "Content-Disposition: form-data; name=\"model\"\r\n\r\n"
            + "whisper-1\r\n"
            + "--TestBoundary\r\n"
            + "Content-Disposition: form-data; name=\"file\"; filename=\"a.wav\"\r\n"
            + "Content-Type: audio/wav\r\n\r\n"
            + "AB\r\n"
            + "--TestBoundary--\r\n"
        #expect(makeForm().body == Data(expected.utf8))
    }

    @Test func usesCRLFOnly() {
        let text = String(decoding: makeForm().body, as: UTF8.self)
        let withoutCRLF = text.replacingOccurrences(of: "\r\n", with: "")
        #expect(!withoutCRLF.contains("\n"))
        #expect(!withoutCRLF.contains("\r"))
    }

    @Test func endsWithClosingBoundary() {
        let text = String(decoding: makeForm().body, as: UTF8.self)
        #expect(text.hasSuffix("--TestBoundary--\r\n"))
    }

    @Test func contentTypeHeader() {
        #expect(makeForm().contentType == "multipart/form-data; boundary=TestBoundary")
    }

    @Test func defaultBoundaryIsRandom() {
        #expect(MultipartFormData().boundary != MultipartFormData().boundary)
    }
}
