import Foundation

/// サーバーの入口。書き込みの返り値も、最新の状態。投げるのは CoreGatewayError
public protocol CoreGateway: Sendable {
    func getCoreState() async throws -> CoreState
    /// routineId の行が無ければ作り、あれば直す
    func saveRoutine(routineId: UUID, cueId: UUID, title: String, clientId: UUID) async throws -> CoreState
    func archiveRoutine(routineId: UUID, clientId: UUID) async throws -> CoreState
    func saveCue(cueId: UUID, title: String, clientId: UUID) async throws -> CoreState
    /// cueIds は自分のきっかけ全部
    func reorderCues(cueIds: [UUID], clientId: UUID) async throws -> CoreState
    func report(_ report: PendingReport) async throws -> CoreState
    func openDiscovery(_ discoveryId: UUID, clientId: UUID) async throws -> CoreState
    /// 出来事を見たことにする
    func ackMoment(_ momentId: UUID, clientId: UUID) async throws -> CoreState
}

public enum CoreGatewayError: Error, Sendable, Equatable {
    /// 返事が無い。届いたかどうか分からない
    case transport
    /// 返事があって断られた
    case server(code: String?)
}

/// サーバーのエラーの番号（この機能で見分けるもの）
public enum CoreErrorCode {
    public static let invalidArgument = "22023"
    public static let notFamilyMember = "42501"
    public static let clientIdConflict = "SC003"
    public static let invalidRoutine = "SC020"
    public static let routineLimit = "SC024"
    public static let routineArchived = "SC025"
    public static let staleOrder = "SC026"
    public static let invalidCue = "SC040"
    public static let notOwner = "SC041"
    public static let cueNotFound = "SC042"
    public static let duplicateCue = "SC043"
    public static let cueLimit = "SC044"
}

extension CoreGatewayError {
    var code: String? {
        if case .server(let code) = self { code } else { nil }
    }

    /// 取り直すと直るエラー
    var needsRefresh: Bool {
        switch code {
        case CoreErrorCode.clientIdConflict, CoreErrorCode.routineArchived, CoreErrorCode.staleOrder,
             CoreErrorCode.notOwner, CoreErrorCode.cueNotFound, CoreErrorCode.duplicateCue:
            true
        default:
            false
        }
    }

    /// 画面に出す文。取り直すだけのエラーは nil
    public var message: String? {
        switch code {
        case CoreErrorCode.notFamilyMember: OwnerText.rejected
        case CoreErrorCode.invalidRoutine: CoreText.routineTooLong
        case CoreErrorCode.routineLimit: CoreText.routineLimit
        case CoreErrorCode.routineArchived: CoreText.routineArchived
        case CoreErrorCode.invalidCue: CoreText.cueTooLong
        case CoreErrorCode.cueLimit: CoreText.cueLimit
        default: needsRefresh ? nil : HomeText.offline
        }
    }
}

/// 最後の状態を端末に置く
public protocol CoreCache: Sendable {
    func load() -> CoreState?
    func save(_ state: CoreState)
    func clear()
}

/// 「状態が変わった」という合図の流れ。中身は持たない
public protocol SignalSource: Sendable {
    func signals() -> AsyncStream<Void>
}

public enum CoreText {
    public static let routineTooLong = "やることは 20 文字までだよ"
    public static let routineLimit = "やることは 50 こまでだよ"
    public static let routineArchived = "このやることは、もう消されているよ"
    public static let cueTooLong = "きっかけは 20 文字までだよ"
    public static let cueLimit = "きっかけは 20 こまでだよ"

    /// 例「朝ごはんのあとに、歯みがき」
    public static func sentence(cue: String, routine: String) -> String {
        "\(cue)に、\(routine)"
    }

    /// 読み上げ用。例「コーヒーをいれたあと を選びました」
    public static func cueSelected(_ title: String) -> String {
        "\(title) を選びました"
    }
}
