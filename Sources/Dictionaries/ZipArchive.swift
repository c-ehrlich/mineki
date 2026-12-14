import Foundation
import ZIPFoundation

/// The indexed importer accepts a containing folder as well as a flat Yomitan ZIP.
struct ZipArchive {
  typealias Entry = ZIPFoundation.Entry
  private let archive: Archive
  let entries: [Entry]

  init(url: URL) throws {
    archive = try Archive(url: url, accessMode: .read)
    entries = archive.filter { $0.type == .file && !$0.path.hasPrefix("__MACOSX/") }
  }

  func data(for entry: Entry) throws -> Data {
    let limit = entry.name.lowercased() == "index.json" ? 1_048_576 : 134_217_728
    guard entry.uncompressedSize <= limit else { throw DictionaryError.oversizedArchive }
    var data = Data()
    let crc = try archive.extract(entry, bufferSize: 65_536) { chunk in
      try Task.checkCancellation()
      guard data.count + chunk.count <= limit else { throw DictionaryError.oversizedArchive }
      data.append(chunk)
    }
    guard crc == entry.checksum, data.count == entry.uncompressedSize else {
      throw DictionaryError.invalidArchive
    }
    return data
  }
}

extension ZIPFoundation.Entry {
  var name: String { (path as NSString).lastPathComponent }
}
