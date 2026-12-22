import Foundation
@main struct Bridge {
    static func main() throws {
        let input = URL(fileURLWithPath: CommandLine.arguments[1])
        let data = try BackupCodec.decode(Data(contentsOf: input))
        guard data.buckets.count == 2, data.links.count == 1, data.totalLinks(in: data.buckets[0].id) == 1, abs(data.links[0].createdAt.timeIntervalSinceNow) < 120 else { fatalError("Invalid extension backup") }
        try BackupCodec.encode(data).write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
        print("Extension → iPhone backup decoder → iPhone export passed")
    }
}
