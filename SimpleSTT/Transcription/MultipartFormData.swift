import Foundation

struct MultipartFormData: Sendable {
    struct FilePart: Sendable {
        let name: String
        let filename: String
        let mimeType: String
        let data: Data
    }

    private static let lineBreak = "\r\n"

    let boundary: String
    private var fields: [(name: String, value: String)] = []
    private var file: FilePart?

    init(boundary: String = "Boundary-\(UUID().uuidString)") {
        self.boundary = boundary
    }

    var contentType: String { "multipart/form-data; boundary=\(boundary)" }

    mutating func addField(name: String, value: String) {
        fields.append((name, value))
    }

    mutating func setFile(name: String, filename: String, mimeType: String, data: Data) {
        file = FilePart(name: name, filename: filename, mimeType: mimeType, data: data)
    }

    var body: Data {
        let crlf = Self.lineBreak
        var data = Data()
        for field in fields {
            data.append("--\(boundary)\(crlf)")
            data.append("Content-Disposition: form-data; name=\"\(field.name)\"\(crlf)\(crlf)")
            data.append("\(field.value)\(crlf)")
        }
        if let file {
            data.append("--\(boundary)\(crlf)")
            data.append("Content-Disposition: form-data; name=\"\(file.name)\"; filename=\"\(file.filename)\"\(crlf)")
            data.append("Content-Type: \(file.mimeType)\(crlf)\(crlf)")
            data.append(file.data)
            data.append(crlf)
        }
        data.append("--\(boundary)--\(crlf)")
        return data
    }
}

private extension Data {
    mutating func append(_ string: String) {
        append(Data(string.utf8))
    }
}
