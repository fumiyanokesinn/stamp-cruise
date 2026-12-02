import Foundation
import StampCore

/// 最後の状態を 1 つのファイルに置く。読めない・書けないときは、写しが無いのと同じに扱う
struct FileCoreCache: CoreCache {
    let url: URL

    init(url: URL = .applicationSupportDirectory.appending(path: "core-state.json")) {
        self.url = url
    }

    func load() -> CoreState? {
        (try? Data(contentsOf: url)).flatMap { try? CoreState(jsonData: $0) }
    }

    func save(_ state: CoreState) {
        guard let data = try? state.jsonData() else { return }
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try? data.write(to: url, options: .atomic)
    }

    func clear() {
        try? FileManager.default.removeItem(at: url)
    }
}
