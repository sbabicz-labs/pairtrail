import Foundation
import Testing
@testable import TraceKit

@Test func pipeDeliversRecordsBeforeEOF() throws {
    let pipe = Pipe()
    let input = TraceInput(pipe.fileHandleForReading)
    let writer = pipe.fileHandleForWriting
    // Bound a regression that waits for the writer to close.
    DispatchQueue.global().asyncAfter(deadline: .now() + 3) { try? writer.close() }

    var parser = PacketLogger()
    try writer.write(contentsOf: PacketLogger.sample.prefix(34))
    let first = try #require(try input.next())
    #expect(try parser.read(first).first?.title == "Low Energy connected")
    try writer.write(contentsOf: PacketLogger.sample.dropFirst(34))
    try writer.close()
    while let chunk = try input.next() { _ = try parser.read(chunk) }
    try parser.finish()
    #expect(parser.count == 9)
}

@Test func followWaitsForAppendAndStopsOnRotation() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let data = PacketLogger.sample
    try data.prefix(20).write(to: url)
    let input = try TraceInput(url, follow: true)
    var parser = PacketLogger()
    #expect(try parser.read(#require(try input.next())).isEmpty)
    #expect(try input.next() == Data())

    let writer = try FileHandle(forWritingTo: url)
    try writer.seekToEnd()
    try writer.write(contentsOf: data.dropFirst(20))
    try writer.close()
    let rest = try #require(try input.next())
    #expect(try parser.read(rest).count == 9)
    try parser.finish()
    try data.write(to: url, options: .atomic)
    #expect(throws: TraceError.self) { try input.next() }

    let follow = try TraceInput(url, follow: true)
    _ = try follow.next()
    try data.prefix(5).write(to: url)
    #expect(throws: TraceError.self) { try follow.next() }
}

@Test func fileInputsRejectNonRegularAndSymlinkPaths() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appendingPathComponent("sample.pklg")
    let alias = folder.appendingPathComponent("alias.pklg")
    try PacketLogger.sample.write(to: file)
    try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: file)
    #expect(throws: TraceError.self) { try TraceInput(folder, follow: false) }
    #expect(throws: TraceError.self) { try TraceInput(URL(fileURLWithPath: "/dev/null"), follow: false) }
    #expect(throws: POSIXError.self) { try TraceInput(alias, follow: false) }
    let reader = try TraceInput(file, follow: false)
    #expect(try reader.next() == PacketLogger.sample)
    #expect(try reader.next() == nil)
}
