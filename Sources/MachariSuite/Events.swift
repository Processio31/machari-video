import SwiftUI
public struct SuiteResource:Identifiable {
    public let id:String
    public let label:String
    public init(_ id:String,_ label:String){self.id = id;self.label = label}
}
struct ShowEvent:Codable,Identifiable {
    var id = UUID(),name = "Nouvel événement",place = "",organizer = "",team = "",notes = "",configuration = ""
    var start = Date(),end = Date().addingTimeInterval(7200),archived = false
    var rows = [SequenceItem]()
    var columns:[String]?
    var hidden:Set<String>?
    var colors:[String:String]?
    var alertMinutes:Int?
    var plannedFinish:Date {schedule().last ?? end}
}
struct SequenceItem:Codable,Identifiable {
    var id = UUID(),title = "Séquence",speaker = "",zone = "",notes = ""
    var minutes = 5,depth = 0,collapsed = false
    var fixed:Date?,began:Date?,finished:Date?,paused:Date?
    var pauses = 0.0
    var state = "À préparer"
    var refs = Set<String>(),ready = [String:String](),instructions = [String:String]()
    var actions = [CueAction]()
    var custom:[String:String]?
    func elapsed(_ now:Date)->Double {max(0,(finished ?? paused ?? now).timeIntervalSince(began ?? now)-pauses)}
}
struct CueAction:Codable,Identifiable {
    var id = UUID(),phase = "Préparer",ref = "",delay = 0
}
