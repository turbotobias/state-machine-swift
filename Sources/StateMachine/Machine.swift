/// No unintended state: a machine is its types and a few functions, and only one that is proved can run.
import Foundation

/// What a state, an event, a job and a law are made of: enums and structs that hold each other, yes or no, `Id`, `Turn` and
/// `Due`. Swift writes the rest of it. A count is an enum too: `enum Tries: Int, Finite { case none, one, two }`.
public protocol Finite: Codable, Hashable, Sendable {}
extension Bool: Finite {}
extension Never: Finite {}
extension Optional: Finite where Wrapped: Finite {}

/// `State` is what it can be, `Event` what can happen, `Job` what is to be done about it, and `Law` the names of the laws.
/// None of it may look at a clock, a file or what an id holds.
public protocol Machine: SendableMetatype {
  associatedtype State: Finite
  associatedtype Event: Finite
  associatedtype Job: Finite = Never
  associatedtype Law: Finite = Never
  /// `static let proved = prove()`, in the file that it is written in.
  static var proved: Proved<Self> { get }
  static var start: State { get }
  /// What it is after `e`. What is to be done goes into `jobs`, in order.
  static func on(_ s: State, _ e: Event, _ now: Now, _ jobs: inout [Job]) -> State
  /// Every event that may do nothing here, always or for some of what it holds: `[.close, .paid(.any)]`. One too many or too
  /// few is refused.
  static func ignores(_ s: State) -> [Event]
  /// What breaks each law.
  static func breaks(_ law: Law, _ move: Move<Self>) -> Bool
  /// The times it waits for, and the event that comes at each.
  static func due(_ s: State) -> [(Due, Event)]
  /// Whether it may stay like this for good.
  static func ends(_ s: State) -> Bool
}
extension Machine {
  public static func due(_ s: State) -> [(Due, Event)] { [] }
  public static func ends(_ s: State) -> Bool { false }
}
extension Machine where Law == Never {
  public static func breaks(_ law: Law, _ move: Move<Self>) -> Bool {}
}
public struct Move<M: Machine>: Sendable {
  public let from: M.State, e: M.Event, to: M.State, jobs: [M.Job]
}
/// One that outlives the program: `Kept` runs it.
public protocol SavedMachine: Machine {
  static var saved: Saved { get }
}
/// What outlives it: the name of its tables, and one of every kind of state and of job that was ever written there, as
/// JSON. All of them have to open, now and later: only add to these.
public struct Saved: Sendable {
  let table: String, states: [String], jobs: [String]
  public init(table: String, states: [String], jobs: [String]) { (self.table, self.states, self.jobs) = (table, states, jobs) }
}

/// What is wrong with it, and the shortest way there.
public struct Wrong: Error, Equatable, CustomStringConvertible {
  public let description: String
  init(_ why: String) { description = why }
}

/// Tells the proof who looked at something that a machine may not count on.
final class Watch: @unchecked Sendable {
  @TaskLocal static var on: Watch?
  var saw: String?
  static func looks(at what: String) { if on?.saw == nil { on?.saw = "it looks at \(what), and only what it is told may count" } }
}

/// Says which one. In a machine it is the same as another, or not: `==`.
public struct Id: Finite, CustomStringConvertible {
  let held: String
  public init(_ text: String) { Watch.looks(at: "an id of its own"); held = text }
  init(held: String) { self.held = held }
  /// Only at the edges.
  public var text: String { Watch.looks(at: "what an id holds"); return held }
  public var description: String { text }
}
/// Says which came first. In a machine it is newer than another, or not: `>`.
public struct Turn: Finite, Comparable, CustomStringConvertible {
  let held: Int64
  public init(_ number: Int64) { Watch.looks(at: "a turn of its own"); held = number }
  init(held: Int64) { self.held = held }
  /// Only at the edges.
  public var number: Int64 { Watch.looks(at: "what a turn holds"); return held }
  public var description: String { "\(number)" }
  public static func < (a: Turn, b: Turn) -> Bool { a.held < b.held }
}
/// A time it waits for. A machine keeps it and hands it on.
public struct Due: Finite, CustomStringConvertible {
  let ms: Int64
  public init(_ date: Date) { self.init(ms: date.ms) }
  init(ms: Int64) { self.ms = ms }
  /// Only at the edges.
  public var date: Date { Watch.looks(at: "what a time holds"); return Date(timeIntervalSince1970: Double(ms) / 1000) }
  public var description: String { "\(date)" }
  public static func later(_ a: Due, _ b: Due) -> Due { a.ms < b.ms ? b : a }
}
extension Date {
  var ms: Int64 { Int64((timeIntervalSince1970 * 1000).rounded(.down)) }
}
public struct Now: Sendable {
  let ms: Int64, stopped: Bool
  public static func + (now: Now, time: Duration) -> Due {
    let (seconds, atto) = time.components
    return Due(ms: now.stopped ? 0 : now.ms + seconds * 1000 + atto / 1_000_000_000_000_000)
  }
}

extension Machine {
  /// What comes first of all that it waits for.
  static func first(_ s: State) -> (Due, Event)? { due(s).min { $0.0.ms < $1.0.ms } }
  /// What it is when everything that has come by `now` was told, one after the other.
  static func come(_ s: State, to now: Int64, tell: (State, Event) throws -> State) rethrows -> State {
    var s = s
    while let (time, e) = first(s), time.ms <= now { s = try tell(s, e) }
    return s
  }
}
