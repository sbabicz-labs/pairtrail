import Foundation

package enum Level: String, Sendable, Encodable {
    case info = "Info"
    case review = "Review"
    case failure = "Failed"
}

package struct Event: Identifiable, Sendable, Encodable {
    package let type = "event"
    package let id: Int
    package let time: Date
    package let device: String
    package let source: String
    package let title: String
    package let detail: String
    package let level: Level
    package let advice: String?

    package init(_ id: Int, _ time: Date, _ device: String, _ source: String,
                 _ title: String, _ detail: String, _ level: Level = .info, _ advice: String? = nil) {
        self.id = id
        self.time = time
        self.device = device
        self.source = source
        self.title = title
        self.detail = detail
        self.level = level
        self.advice = advice
    }
}
