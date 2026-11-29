// SPDX-License-Identifier: MPL-2.0

import Foundation
import Compression
import Darwin

enum ArchiveError: LocalizedError {
    case unsupported(String)
    case corrupt(String)
    case notEnoughSpace(Int64)
    case noGame(String)
    case noSevenZipSupport
    case encrypted

    var errorDescription: String? {
        switch self {
        case .unsupported(let what):
            return locf("The archive uses something EspressU can't read (%@).", what)
        case .corrupt(let what):
            return locf("The archive is damaged (%@).", what)
        case .notEnoughSpace(let bytes):
            let size = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
            return locf("Not enough free space to unpack this archive. It needs about %@.", size)
        case .noGame(let name):
            return locf("No game was found inside %@. EspressU looks for .wua, .wux, .wud, .iso, .rpx and .wuhb files, and for Wii U game folders.", name)
        case .noSevenZipSupport:
            return loc("This device doesn't have the library EspressU uses to read .7z files. Unpack it on a computer, or compress it as a .zip, and import that instead.")
        case .encrypted:
            return loc("The archive is password protected. EspressU can't open those.")
        }
    }
}

/// Unpacks .zip and .7z archives to a folder and finds the game inside.
///
/// Zip files are read by EspressU's own streaming reader: any size (Zip64 is supported), stored or
/// deflated, and only a small buffer is held in memory. 7z files are read with the libarchive that
/// ships with iOS, loaded when needed. If a device doesn't have it, .7z import says so.
enum ArchiveExtractor {
    static let supportedExtensions: Set<String> = ["zip", "7z"]

    static func isArchive(_ url: URL) -> Bool {
        supportedExtensions.contains(url.pathExtension.lowercased())
    }

    struct FoundGame {
        let url: URL
        let name: String
    }

    static func extract(_ archive: URL, to directory: URL, progress: ((Double) -> Void)? = nil) throws {
        switch archive.pathExtension.lowercased() {
        case "zip": try StreamingZip(url: archive).extract(to: directory, progress: progress)
        case "7z": try SystemArchive.extract(archive, to: directory)
        default: throw ArchiveError.unsupported(archive.pathExtension)
        }
    }

    /// Looks through an unpacked archive for games: Wii U game folders, and ROM files that are not
    /// part of a game folder. A folder counts as a game as soon as it looks like one, so its own
    /// contents are never listed as separate games.
    static func findGames(in root: URL, archiveName: String) -> [FoundGame] {
        if GameManager.looksLikeWiiUDump(root) || GameManager.looksLikeNUSDump(root) {
            return [FoundGame(url: root, name: archiveName)]
        }
        let fileManager = FileManager.default
        var found: [FoundGame] = []

        func walk(_ directory: URL, depth: Int) {
            guard depth < 6,
                  let children = try? fileManager.contentsOfDirectory(
                    at: directory, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
            else { return }
            for child in children.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                let isDirectory = (try? child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                if isDirectory {
                    if GameManager.looksLikeWiiUDump(child) || GameManager.looksLikeNUSDump(child) {
                        found.append(FoundGame(url: child, name: child.lastPathComponent))
                    } else {
                        walk(child, depth: depth + 1)
                    }
                } else if GameManager.isValidROMFile(at: child) {
                    found.append(FoundGame(url: child, name: child.lastPathComponent))
                }
            }
        }

        walk(root, depth: 0)
        return found
    }

    static func requireFreeSpace(_ bytes: Int64, at url: URL) throws {
        let spare: Int64 = 256 * 1024 * 1024
        let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        if let free = values?.volumeAvailableCapacityForImportantUsage, free < bytes + spare {
            throw ArchiveError.notEnoughSpace(bytes + spare)
        }
    }
}

// MARK: - Zip

private struct StreamingZip {
    struct Entry {
        let name: String
        let method: UInt16
        let crc: UInt32
        let compressedSize: UInt64
        let size: UInt64
        let localOffset: UInt64
        let isDirectory: Bool
        let isSymlink: Bool
        let encrypted: Bool
    }

    let url: URL
    let entries: [Entry]
    private let fileSize: UInt64

    init(url: URL) throws {
        self.url = url
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let size = try handle.seekToEnd()
        self.fileSize = size
        self.entries = try StreamingZip.readDirectory(handle, fileSize: size)
    }

    // Little-endian integer of `count` bytes at `offset`.
    private static func le(_ data: Data, _ offset: Int, _ count: Int) -> UInt64 {
        var value: UInt64 = 0
        for index in 0..<count {
            value |= UInt64(data[data.startIndex + offset + index]) << UInt64(8 * index)
        }
        return value
    }

    private static func read(_ handle: FileHandle, at offset: UInt64, count: Int) throws -> Data {
        try handle.seek(toOffset: offset)
        guard let data = try handle.read(upToCount: count), data.count == count else {
            throw ArchiveError.corrupt("the file is cut short")
        }
        return data
    }

    private static func readDirectory(_ handle: FileHandle, fileSize: UInt64) throws -> [Entry] {
        guard fileSize >= 22 else { throw ArchiveError.corrupt("not a zip file") }
        let tailSize = Int(min(fileSize, 22 + 65_535))
        let tailStart = fileSize - UInt64(tailSize)
        let tail = try read(handle, at: tailStart, count: tailSize)

        var eocd = -1
        var i = tail.count - 22
        while i >= 0 {
            if le(tail, i, 4) == 0x0605_4b50 { eocd = i; break }
            i -= 1
        }
        guard eocd >= 0 else { throw ArchiveError.corrupt("not a zip file") }

        guard le(tail, eocd + 4, 2) == 0, le(tail, eocd + 6, 2) == 0 else {
            throw ArchiveError.unsupported("a zip split into several parts")
        }
        var entryCount = le(tail, eocd + 10, 2)
        var directorySize = le(tail, eocd + 12, 4)
        var directoryOffset = le(tail, eocd + 16, 4)

        if entryCount == 0xFFFF || directorySize == 0xFFFF_FFFF || directoryOffset == 0xFFFF_FFFF {
            let eocdPosition = tailStart + UInt64(eocd)
            guard eocdPosition >= 20 else { throw ArchiveError.corrupt("Zip64 locator") }
            let locator = try read(handle, at: eocdPosition - 20, count: 20)
            guard le(locator, 0, 4) == 0x0706_4b50 else { throw ArchiveError.corrupt("Zip64 locator") }
            let record = try read(handle, at: le(locator, 8, 8), count: 56)
            guard le(record, 0, 4) == 0x0606_4b50 else { throw ArchiveError.corrupt("Zip64 directory") }
            entryCount = le(record, 32, 8)
            directorySize = le(record, 40, 8)
            directoryOffset = le(record, 48, 8)
        }

        guard entryCount <= 1_000_000, directorySize <= 512 * 1024 * 1024,
              directoryOffset + directorySize <= fileSize else {
            throw ArchiveError.corrupt("directory position")
        }
        let directory = try read(handle, at: directoryOffset, count: Int(directorySize))

        var entries: [Entry] = []
        entries.reserveCapacity(Int(entryCount))
        var p = 0
        for _ in 0..<Int(entryCount) {
            guard p + 46 <= directory.count, le(directory, p, 4) == 0x0201_4b50 else {
                throw ArchiveError.corrupt("directory entry")
            }
            let flags = le(directory, p + 8, 2)
            let method = UInt16(le(directory, p + 10, 2))
            let crc = UInt32(le(directory, p + 16, 4))
            var compressed = le(directory, p + 20, 4)
            var size = le(directory, p + 24, 4)
            let nameLength = Int(le(directory, p + 28, 2))
            let extraLength = Int(le(directory, p + 30, 2))
            let commentLength = Int(le(directory, p + 32, 2))
            let attributes = le(directory, p + 38, 4)
            var offset = le(directory, p + 42, 4)
            guard p + 46 + nameLength + extraLength + commentLength <= directory.count else {
                throw ArchiveError.corrupt("directory entry length")
            }

            // Zip64: the real sizes and offset live in extra field 0x0001, in this order.
            var q = p + 46 + nameLength
            let extraEnd = q + extraLength
            while q + 4 <= extraEnd {
                let id = le(directory, q, 2)
                let length = Int(le(directory, q + 2, 2))
                var field = q + 4
                let fieldEnd = min(q + 4 + length, extraEnd)
                if id == 0x0001 {
                    if size == 0xFFFF_FFFF, field + 8 <= fieldEnd { size = le(directory, field, 8); field += 8 }
                    if compressed == 0xFFFF_FFFF, field + 8 <= fieldEnd { compressed = le(directory, field, 8); field += 8 }
                    if offset == 0xFFFF_FFFF, field + 8 <= fieldEnd { offset = le(directory, field, 8); field += 8 }
                }
                q += 4 + length
            }

            let nameStart = directory.startIndex + p + 46
            let nameData = directory.subdata(in: nameStart..<(nameStart + nameLength))
            guard let name = String(data: nameData, encoding: .utf8) ?? String(data: nameData, encoding: .isoLatin1) else {
                throw ArchiveError.corrupt("entry name")
            }
            let mode = (attributes >> 16) & 0xF000
            entries.append(Entry(name: name, method: method, crc: crc, compressedSize: compressed, size: size,
                                 localOffset: offset, isDirectory: name.hasSuffix("/"),
                                 isSymlink: mode == 0xA000, encrypted: flags & 1 != 0))
            p += 46 + nameLength + extraLength + commentLength
        }
        return entries
    }

    func extract(to directory: URL, progress: ((Double) -> Void)?) throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)

        let files = entries.filter { !$0.isDirectory && !$0.isSymlink }
        let total = files.reduce(UInt64(0)) { $0 + $1.size }
        try ArchiveExtractor.requireFreeSpace(Int64(clamping: total), at: directory)

        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        let bufferSize = 1 << 20
        let source = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        let output = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        defer {
            source.deallocate()
            output.deallocate()
        }

        var done: UInt64 = 0
        for entry in entries {
            try Task.checkCancellation()
            guard let parts = try MiniZip.safeComponents(entry.name) else { continue }
            if entry.isSymlink { continue }

            var target = directory
            for part in parts { target.appendPathComponent(part) }

            if entry.isDirectory {
                try fileManager.createDirectory(at: target, withIntermediateDirectories: true)
                continue
            }
            if entry.encrypted { throw ArchiveError.encrypted }
            try fileManager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try extractEntry(entry, from: handle, to: target, source: source, output: output, bufferSize: bufferSize) { bytes in
                done += bytes
                progress?(Double(done) / Double(max(total, 1)))
            }
        }
    }

    private func extractEntry(_ entry: Entry, from handle: FileHandle, to target: URL,
                              source: UnsafeMutablePointer<UInt8>, output: UnsafeMutablePointer<UInt8>,
                              bufferSize: Int, onBytes: (UInt64) -> Void) throws {
        let header = try StreamingZip.read(handle, at: entry.localOffset, count: 30)
        guard StreamingZip.le(header, 0, 4) == 0x0403_4b50 else {
            throw ArchiveError.corrupt("header of \(entry.name)")
        }
        let dataStart = entry.localOffset + 30
            + StreamingZip.le(header, 26, 2) + StreamingZip.le(header, 28, 2)
        guard dataStart + entry.compressedSize <= fileSize else {
            throw ArchiveError.corrupt("\(entry.name) is cut short")
        }

        guard FileManager.default.createFile(atPath: target.path, contents: nil) else {
            throw ArchiveError.corrupt("could not create \(entry.name)")
        }
        let out = try FileHandle(forWritingTo: target)
        defer { try? out.close() }
        try handle.seek(toOffset: dataStart)

        var crc: UInt32 = 0xFFFF_FFFF
        var written: UInt64 = 0

        switch entry.method {
        case 0:
            var remaining = entry.compressedSize
            while remaining > 0 {
                let want = Int(min(UInt64(bufferSize), remaining))
                guard let chunk = try handle.read(upToCount: want), chunk.count == want else {
                    throw ArchiveError.corrupt("\(entry.name) is cut short")
                }
                chunk.withUnsafeBytes { crc = StreamingZip.crcUpdate(crc, $0) }
                try out.write(contentsOf: chunk)
                remaining -= UInt64(want)
                written += UInt64(want)
                onBytes(UInt64(want))
            }

        case 8:
            var stream = compression_stream(dst_ptr: output, dst_size: bufferSize,
                                            src_ptr: UnsafePointer(source), src_size: 0, state: nil)
            guard compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else {
                throw ArchiveError.unsupported("deflate")
            }
            defer { compression_stream_destroy(&stream) }

            var remaining = entry.compressedSize
            var idleRounds = 0
            var finished = false
            while !finished {
                if stream.src_size == 0, remaining > 0 {
                    let want = Int(min(UInt64(bufferSize), remaining))
                    guard let chunk = try handle.read(upToCount: want), chunk.count == want else {
                        throw ArchiveError.corrupt("\(entry.name) is cut short")
                    }
                    chunk.copyBytes(to: source, count: want)
                    stream.src_ptr = UnsafePointer(source)
                    stream.src_size = want
                    remaining -= UInt64(want)
                }
                stream.dst_ptr = output
                stream.dst_size = bufferSize
                let flags: Int32 = remaining == 0 ? Int32(COMPRESSION_STREAM_FINALIZE.rawValue) : 0
                let status = compression_stream_process(&stream, flags)

                let produced = bufferSize - stream.dst_size
                if produced > 0 {
                    idleRounds = 0
                    crc = StreamingZip.crcUpdate(crc, UnsafeRawBufferPointer(start: output, count: produced))
                    try out.write(contentsOf: Data(bytesNoCopy: output, count: produced, deallocator: .none))
                    written += UInt64(produced)
                    onBytes(UInt64(produced))
                } else {
                    idleRounds += 1
                }

                switch status {
                case COMPRESSION_STATUS_OK:
                    if idleRounds > 4 { throw ArchiveError.corrupt("\(entry.name) won't unpack") }
                case COMPRESSION_STATUS_END:
                    finished = true
                default:
                    throw ArchiveError.corrupt("\(entry.name) won't unpack")
                }
            }

        default:
            throw ArchiveError.unsupported("compression method \(entry.method)")
        }

        guard written == entry.size, (crc ^ 0xFFFF_FFFF) == entry.crc else {
            throw ArchiveError.corrupt("checksum of \(entry.name)")
        }
    }

    private static let crcTable: [UInt32] = (0..<256).map { n -> UInt32 in
        var c = UInt32(n)
        for _ in 0..<8 { c = (c & 1) != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }

    private static func crcUpdate(_ crc: UInt32, _ bytes: UnsafeRawBufferPointer) -> UInt32 {
        var c = crc
        crcTable.withUnsafeBufferPointer { table in
            for byte in bytes { c = table[Int((c ^ UInt32(byte)) & 0xFF)] ^ (c >> 8) }
        }
        return c
    }
}

// MARK: - 7z (through the libarchive that ships with iOS)

private enum SystemArchive {
    private typealias Reader = OpaquePointer

    private struct API: @unchecked Sendable {
        let new: @convention(c) () -> Reader?
        let supportAllFormats: @convention(c) (Reader?) -> Int32
        let supportAllFilters: @convention(c) (Reader?) -> Int32
        let openFilename: @convention(c) (Reader?, UnsafePointer<CChar>?, Int) -> Int32
        let nextHeader: @convention(c) (Reader?, UnsafeMutablePointer<OpaquePointer?>?) -> Int32
        let entryPath: @convention(c) (OpaquePointer?) -> UnsafePointer<CChar>?
        let entryFiletype: @convention(c) (OpaquePointer?) -> UInt16
        let readDataBlock: @convention(c) (Reader?, UnsafeMutablePointer<UnsafeRawPointer?>?,
                                           UnsafeMutablePointer<Int>?, UnsafeMutablePointer<Int64>?) -> Int32
        let free: @convention(c) (Reader?) -> Int32
        let errorString: @convention(c) (Reader?) -> UnsafePointer<CChar>?
    }

    private static let api: API? = {
        let paths = ["/usr/lib/libarchive.2.dylib", "/usr/lib/libarchive.dylib", "libarchive.2.dylib"]
        guard let library = paths.lazy.compactMap({ dlopen($0, RTLD_NOW) }).first else { return nil }

        func load<T>(_ name: String) -> T? {
            guard let symbol = dlsym(library, name) else { return nil }
            return unsafeBitCast(symbol, to: T.self)
        }

        guard
            let new: @convention(c) () -> Reader? = load("archive_read_new"),
            let supportAllFormats: @convention(c) (Reader?) -> Int32 = load("archive_read_support_format_all"),
            let supportAllFilters: @convention(c) (Reader?) -> Int32 = load("archive_read_support_filter_all"),
            let openFilename: @convention(c) (Reader?, UnsafePointer<CChar>?, Int) -> Int32 = load("archive_read_open_filename"),
            let nextHeader: @convention(c) (Reader?, UnsafeMutablePointer<OpaquePointer?>?) -> Int32 = load("archive_read_next_header"),
            let entryPath: @convention(c) (OpaquePointer?) -> UnsafePointer<CChar>? = load("archive_entry_pathname"),
            let entryFiletype: @convention(c) (OpaquePointer?) -> UInt16 = load("archive_entry_filetype"),
            let readDataBlock: @convention(c) (Reader?, UnsafeMutablePointer<UnsafeRawPointer?>?,
                                               UnsafeMutablePointer<Int>?, UnsafeMutablePointer<Int64>?) -> Int32 = load("archive_read_data_block"),
            let free: @convention(c) (Reader?) -> Int32 = load("archive_read_free"),
            let errorString: @convention(c) (Reader?) -> UnsafePointer<CChar>? = load("archive_error_string")
        else { return nil }

        return API(new: new, supportAllFormats: supportAllFormats, supportAllFilters: supportAllFilters,
                   openFilename: openFilename, nextHeader: nextHeader, entryPath: entryPath,
                   entryFiletype: entryFiletype, readDataBlock: readDataBlock, free: free, errorString: errorString)
    }()

    static func extract(_ archive: URL, to directory: URL) throws {
        guard let api, let reader = api.new() else { throw ArchiveError.noSevenZipSupport }
        defer { _ = api.free(reader) }
        _ = api.supportAllFormats(reader)
        _ = api.supportAllFilters(reader)

        func message() -> String {
            api.errorString(reader).map { String(cString: $0) } ?? "unknown error"
        }

        guard api.openFilename(reader, archive.path, 1 << 20) == 0 else {
            throw ArchiveError.corrupt(message())
        }

        let fileManager = FileManager.default
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)

        var entry: OpaquePointer?
        var sinceSpaceCheck: Int64 = 0
        while true {
            try Task.checkCancellation()
            let status = api.nextHeader(reader, &entry)
            if status == 1 { break }                       // end of archive
            guard status == 0 || status == -20 else { throw ArchiveError.corrupt(message()) }
            guard let cPath = api.entryPath(entry) else { continue }

            guard let parts = try MiniZip.safeComponents(String(cString: cPath)) else { continue }
            var target = directory
            for part in parts { target.appendPathComponent(part) }

            let type = api.entryFiletype(entry) & 0xF000
            if type == 0x4000 {
                try fileManager.createDirectory(at: target, withIntermediateDirectories: true)
                continue
            }
            guard type == 0x8000 else { continue }         // skip links and special files

            try fileManager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            guard fileManager.createFile(atPath: target.path, contents: nil) else {
                throw ArchiveError.corrupt("could not create \(target.lastPathComponent)")
            }
            let out = try FileHandle(forWritingTo: target)
            defer { try? out.close() }

            while true {
                var block: UnsafeRawPointer?
                var size = 0
                var offset: Int64 = 0
                let result = api.readDataBlock(reader, &block, &size, &offset)
                if result == 1 { break }
                guard result == 0 || result == -20 else { throw ArchiveError.corrupt(message()) }
                guard let block, size > 0 else { continue }
                try out.seek(toOffset: UInt64(offset))
                try out.write(contentsOf: Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: block),
                                               count: size, deallocator: .none))
                sinceSpaceCheck += Int64(size)
                if sinceSpaceCheck > 256 * 1024 * 1024 {
                    try ArchiveExtractor.requireFreeSpace(0, at: directory)
                    sinceSpaceCheck = 0
                }
            }
        }
    }
}
