import CZlib
import Foundation

/// Read-only access to the entries of a ZIP archive. Yomitan dictionaries are
/// ordinary ZIP files of JSON banks, so the app needs only the stored and
/// deflated methods that archives in the wild use.
public struct ZipArchive: Sendable {
  public struct Entry: Sendable, Equatable {
    public let name: String
    let method: UInt16
    let compressedSize: UInt64
    let uncompressedSize: UInt64
    let localHeaderOffset: UInt64
    let flags: UInt16
  }

  private enum Signature {
    static let localHeader: UInt32 = 0x0403_4b50
    static let centralDirectory: UInt32 = 0x0201_4b50
    static let endOfCentralDirectory: UInt32 = 0x0605_4b50
    static let zip64EndOfCentralDirectory: UInt32 = 0x0606_4b50
    static let zip64Locator: UInt32 = 0x0706_4b50
  }

  private let data: Data
  public let entries: [Entry]

  public init(url: URL) throws {
    let values = try url.resourceValues(forKeys: [.fileSizeKey])
    // Map the file so a large archive is not copied into memory. Every read
    // slices only the bytes for one entry bank.
    if (values.fileSize ?? 0) > 64 * 1024 * 1024 {
      data = try Data(contentsOf: url, options: [.mappedIfSafe])
    } else {
      data = try Data(contentsOf: url)
    }
    entries = try Self.readEntries(from: data)
  }

  /// Match by the final path component so archives with a top-level folder
  /// (common for Japanese dictionaries) import the same way as flat ones.
  public func entries(named name: String) -> [Entry] {
    let target = (name as NSString).lastPathComponent.lowercased()
    return entries.filter { ($0.name as NSString).lastPathComponent.lowercased() == target }
  }

  public func entry(named name: String) -> Entry? {
    entries(named: name).first
  }

  public func data(for entry: Entry) throws -> Data {
    let local = try localHeader(at: entry.localHeaderOffset)
    let nameLength = Int(local.nameLength)
    let extraLength = Int(local.extraLength)
    let start = Int(entry.localHeaderOffset) + 30 + nameLength + extraLength
    let end = start + Int(entry.compressedSize)
    guard start >= 0, end <= data.count, start <= end else {
      throw ZipError.truncatedArchive
    }
    let payload = data.subdata(in: start..<end)
    switch entry.method {
    case 0:
      return payload
    case 8:
      return try Self.inflate(payload, expectedSize: entry.uncompressedSize)
    default:
      throw ZipError.unsupportedCompression(entry.method)
    }
  }

  public enum ZipError: Error, Equatable {
    case notAnArchive
    case truncatedArchive
    case unsupportedCompression(UInt16)
    case unsupportedEntry(String)
    case decompressionFailed
    case missingEntry(String)
  }

  // MARK: - Reading

  private struct LocalHeader {
    let nameLength: UInt16
    let extraLength: UInt16
  }

  private func localHeader(at offset: UInt64) throws -> LocalHeader {
    guard offset <= UInt64(data.count), offset + 30 <= UInt64(data.count) else {
      throw ZipError.truncatedArchive
    }
    let base = Int(offset)
    guard data.uint32(at: base) == Signature.localHeader else {
      throw ZipError.truncatedArchive
    }
    return LocalHeader(
      nameLength: data.uint16(at: base + 26), extraLength: data.uint16(at: base + 28))
  }

  private static func readEntries(from data: Data) throws -> [Entry] {
    guard let eocd = data.lastIndex(of: Signature.endOfCentralDirectory),
      eocd + 22 <= data.count
    else { throw ZipError.notAnArchive }

    var directoryOffset = UInt64(data.uint32(at: eocd + 16))
    var count = UInt64(data.uint16(at: eocd + 10))
    var recordSize = UInt64(46)

    // ZIP64 stores the real values in a separate record referenced by a locator.
    if directoryOffset == UInt64(UInt32.max) || count == UInt64(UInt16.max),
      let locator = data.lastIndex(of: Signature.zip64Locator, before: eocd),
      locator + 20 <= data.count
    {
      let zip64Offset = data.uint64(at: locator + 8)
      if zip64Offset + 56 <= UInt64(data.count),
        data.uint32(at: Int(zip64Offset)) == Signature.zip64EndOfCentralDirectory
      {
        count = data.uint64(at: Int(zip64Offset) + 32)
        directoryOffset = data.uint64(at: Int(zip64Offset) + 48)
        recordSize = 56
      }
    }

    var offset = directoryOffset
    var entries: [Entry] = []
    entries.reserveCapacity(Int(min(count, 4096)))
    for _ in 0..<count {
      guard offset + recordSize <= UInt64(data.count),
        data.uint32(at: Int(offset)) == Signature.centralDirectory
      else { throw ZipError.truncatedArchive }
      let base = Int(offset)
      let flags = data.uint16(at: base + 8)
      let method = data.uint16(at: base + 10)
      var compressedSize = UInt64(data.uint32(at: base + 20))
      var uncompressedSize = UInt64(data.uint32(at: base + 24))
      let nameLength = data.uint16(at: base + 28)
      let extraLength = data.uint16(at: base + 30)
      let commentLength = data.uint16(at: base + 32)
      var localHeaderOffset = UInt64(data.uint32(at: base + 42))

      let nameStart = base + 46
      let extraStart = nameStart + Int(nameLength)
      guard extraStart + Int(extraLength) <= data.count else { throw ZipError.truncatedArchive }
      let name = String(decoding: data.subdata(in: nameStart..<extraStart), as: UTF8.self)

      var extra = extraStart
      let extraEnd = extraStart + Int(extraLength)
      while extra + 4 <= extraEnd {
        let tag = data.uint16(at: extra)
        let size = Int(data.uint16(at: extra + 2))
        let body = extra + 4
        guard body + size <= extraEnd else { break }
        if tag == 0x0001 {
          var cursor = body
          if uncompressedSize == UInt64(UInt32.max), cursor + 8 <= body + size {
            uncompressedSize = data.uint64(at: cursor)
            cursor += 8
          }
          if compressedSize == UInt64(UInt32.max), cursor + 8 <= body + size {
            compressedSize = data.uint64(at: cursor)
            cursor += 8
          }
          if localHeaderOffset == UInt64(UInt32.max), cursor + 8 <= body + size {
            localHeaderOffset = data.uint64(at: cursor)
          }
        }
        extra = body + size
      }

      if !name.hasSuffix("/") {
        entries.append(
          Entry(
            name: name, method: method, compressedSize: compressedSize,
            uncompressedSize: uncompressedSize, localHeaderOffset: localHeaderOffset,
            flags: flags))
      }
      offset += 46 + UInt64(nameLength) + UInt64(extraLength) + UInt64(commentLength)
    }
    return entries
  }

  private static func inflate(_ payload: Data, expectedSize: UInt64) throws -> Data {
    var output: UnsafeMutablePointer<UInt8>?
    var length: UInt = 0
    let status = payload.withUnsafeBytes { bytes -> Int32 in
      guard let base = bytes.bindMemory(to: UInt8.self).baseAddress else { return -7 }
      return czlib_inflate_raw(base, UInt(payload.count), &output, &length)
    }
    guard status == 0, let output else { throw ZipError.decompressionFailed }
    defer { czlib_free(output) }
    guard expectedSize == 0 || UInt64(length) == expectedSize else {
      throw ZipError.decompressionFailed
    }
    return Data(bytes: output, count: Int(length))
  }
}

extension Data {
  func uint16(at offset: Int) -> UInt16 {
    UInt16(self[offset]) | UInt16(self[offset + 1]) << 8
  }

  func uint32(at offset: Int) -> UInt32 {
    UInt32(self[offset]) | UInt32(self[offset + 1]) << 8 | UInt32(self[offset + 2]) << 16
      | UInt32(self[offset + 3]) << 24
  }

  func uint64(at offset: Int) -> UInt64 {
    UInt64(uint32(at: offset)) | UInt64(uint32(at: offset + 4)) << 32
  }

  func lastIndex(of value: UInt32, before limit: Int? = nil) -> Int? {
    let end = Swift.min(limit ?? count, count)
    guard end >= 4 else { return nil }
    var index = end - 4
    while index >= 0 {
      if uint32(at: index) == value { return index }
      index -= 1
    }
    return nil
  }
}
