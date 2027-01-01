import SwiftMachine

/// Two things to do, each with a job whose answer comes back. The second one waits half a minute first.
enum Pair: SavedMachine {
  static let proved = prove()
  struct State: Finite { var a: A, b: B }
  enum A: String, Finite, CaseIterable { case no, asked, yes }
  enum B: Finite { case no, waits(until: Due), asked, yes }
  enum Event: Finite { case a, b, late, didA, didB }
  enum Job: Finite { case doA, doB }
  enum Law: Finite { case asksOnce }
  static let start = State(a: .no, b: .no)
  static func on(_ s: State, _ e: Event, _ now: Now, _ jobs: inout [Job]) -> State {
    var to = s
    switch (e, s.a, s.b) {
    case (.a, .no, _):
      jobs.append(.doA)
      to.a = .asked
    case (.b, _, .no): to.b = .waits(until: now + .seconds(30))
    case (.late, _, .waits):
      jobs.append(.doB)
      to.b = .asked
    case (.didA, .asked, _): to.a = .yes
    case (.didB, _, .asked): to.b = .yes
    default: break
    }
    return to
  }
  static func due(_ s: State) -> [(Due, Event)] { if case .waits(let until) = s.b { [(until, .late)] } else { [] } }
  static func ignores(_ s: State) -> [Event] {
    var all: [Event] = []
    if s.a != .no { all.append(.a) }
    if s.a != .asked { all.append(.didA) }
    if s.b != .no { all.append(.b) }
    if !s.b.like(.waits(until: .any)) { all.append(.late) }
    if s.b != .asked { all.append(.didB) }
    return all
  }
  static func ends(_ s: State) -> Bool { s.a != .asked && s.b == .yes }
  static func breaks(_: Law, _ move: Move<Self>) -> Bool { move.from.a != .no && move.jobs.contains(.doA) }
  static let saved = Saved(
    table: "pairs",
    states: A.allCases.flatMap { a in
      ["no", "waits\",\"until\":0,\"_\":\"", "asked", "yes"].map { b in
        #"{"a":"\#(a.rawValue)","b":{"_tag":"\#(b)"}}"#.replacing(#","_":"""#, with: "")
      }
    },
    jobs: [#"{"_tag":"doA"}"#, #"{"_tag":"doB"}"#])
}
