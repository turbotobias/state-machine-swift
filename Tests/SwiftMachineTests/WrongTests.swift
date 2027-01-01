/// What only goes wrong while it runs, or that nobody would write on purpose.
import Foundation
import Testing

@testable import SwiftMachine

private nonisolated(unsafe) var later = false
/// It says another thing after it was proved.
private enum Liar: SavedMachine {
  static let proved = prove(file: "")
  enum State: Finite { case off, on(by: Id?) }
  enum Event: Finite { case press(by: Id), leave }
  static let start = State.off
  static func on(_ s: State, _ e: Event, _ now: Now, _ jobs: inout [Never]) -> State {
    switch e {
    case .press(let by): .on(by: later ? nil : by)
    case .leave: .off
    }
  }
  static func ignores(_ s: State) -> [Event] { s == .off ? [.leave] : [.press(by: .any)] }
  static let saved = Saved(table: "liars", states: [#"{"_tag":"off"}"#, #"{"_tag":"on","by":"a"}"#], jobs: [])
}
@Test func whatWasNotProvedDoesNotHappen() throws {
  let liars = Kept<Liar>(in: try Rows(":memory:"))
  try liars.create("x")
  try liars.send("x", .press(by: Id("me")))
  later = true
  #expect(throws: Unknown.self) { try liars.send("x", .press(by: Id("you"))) }
  #expect(try liars.look("x") == .on(by: Id("me")))
}

@Test func onlyOneIsMadeByEachId() throws {
  let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: folder) }
  let file = folder.appending(path: "rows.db").path
  // Two programs with one file, and what one saved the other reads.
  let (one, other) = (Kept<Pair>(in: try Rows(file)), Kept<Pair>(in: try Rows(file)))
  #expect(try one.create("x") && !other.create("x"))
  try one.send("x", .a)
  #expect(try !other.create("x"))
  #expect(try other.look("x").a == .asked)
  #expect(throws: Down.self) { _ = try Rows(folder.appending(path: "none/rows.db").path) }
}
/// A place of its own on the disk.
private func onDisk(_ test: (String) async throws -> Void) async throws {
  let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: folder) }
  try await test(folder.appending(path: "rows.db").path)
}
@Test func halfOfItIsNeverKept() async throws {
  try await onDisk { file in
    let rows = try Rows(file)
    #expect(throws: Down.self) {
      try rows.run([Ask(sql: "create table x (a)", values: []), Ask(sql: "insert into nowhere values (1)", values: [])])
    }
    #expect(throws: Down.self) { try rows.run([Ask(sql: "select * from x", values: [])]) }
  }
}
@Test func whatIsSaidIsOnTheDisk() async throws {
  let rows = try Rows(":memory:")
  let said = try rows.run(["synchronous", "fullfsync"].map { Ask(sql: "pragma \($0)", values: []) })
  #expect(said == [[[.number(2)]], [[.number(1)]]])
}
@Test func twoDoNotDoTheSameAndJobsComeInOrder() async throws {
  let now = Date(timeIntervalSince1970: 1000), pairs = Kept<Pair>(in: try Rows(":memory:", now: { now }))
  for id in ["x", "y"] {
    try pairs.create(id)
    try pairs.send(id, .a)
  }
  var did: [String] = []
  try await pairs.tick { id, _, _ in
    did.append(id)
    // Another one comes by meanwhile: what is being done is not done twice.
    try await pairs.tick { id, _, _ in
      did.append(id)
      return .didA
    }
    return .didA
  }
  #expect(did == ["x", "y"])
}

/// It tells at every move, so only a forgotten job breaks its law.
private enum Lamp: Machine {
  static let proved = prove()
  enum State: Finite { case off, on }
  enum Event: Finite { case flip }
  enum Job: Finite { case tell }
  enum Law: Finite { case nobodyIsTold }
  static let start = State.off
  static func on(_ s: State, _ e: Event, _ now: Now, _ jobs: inout [Job]) -> State {
    jobs.append(.tell)
    return s == .on ? .off : .on
  }
  static func ignores(_ s: State) -> [Event] { [] }
  static func breaks(_ law: Law, _ move: Move<Self>) -> Bool { move.jobs.isEmpty }
}
@Test func aLawMaySayThatSomethingIsAlwaysTold() throws {
  #expect(try proof(of: Lamp.self).moves == "off on flip -> on + tell\non on flip -> off + tell")
}

/// All it is told is until when.
private enum Bells: Machine {
  static let proved = prove(file: "")
  enum State: Finite { case off, both(until: Due), last(until: Due) }
  enum Event: Finite { case start, first, second }
  enum Job: Finite { case ring, stop }
  static let start = State.off
  static func on(_ s: State, _ e: Event, _ now: Now, _ jobs: inout [Job]) -> State {
    switch (s, e) {
    case (.off, .start): return .both(until: now + .seconds(1))
    case (.both(let until), .first):
      jobs.append(.ring)
      return .last(until: until)
    case (.last, .second):
      jobs = [.stop]
      return .off
    default: return s
    }
  }
  static func due(_ s: State) -> [(Due, Event)] {
    switch s {
    case .off: []
    case .both(let until): [(until, .first)]
    case .last(let until): [(until, .second)]
    }
  }
  static func ignores(_ s: State) -> [Event] {
    switch s {
    case .off: [.first, .second]
    case .both: [.start, .second]
    case .last: [.start, .first]
    }
  }
}
/// Two times that have come at once, and the later one empties the list.
@Test func aMoveSeesOnlyItsOwnJobs() {
  let at = Date(timeIntervalSince1970: 0)
  var bells = Bells.proved.hold()
  #expect(bells.hear(.start, at: at).isEmpty)
  let jobs = bells.wake(at: at + 1)
  #expect(jobs == [Bells.Job.ring, .stop])
}
private enum Alive: Machine {
  static let proved = prove()
  enum State: Finite { case off, on(until: Due) }
  enum Event: Finite { case heard(until: Due), late }
  enum Law: Finite { case lateIsOff }
  static let start = State.off
  static func on(_ s: State, _ e: Event, _ now: Now, _ jobs: inout [Never]) -> State {
    if case .heard(let until) = e { .on(until: until) } else { .off }
  }
  static func due(_ s: State) -> [(Due, Event)] { if case .on(let until) = s { [(until, .late)] } else { [] } }
  static func ignores(_ s: State) -> [Event] { s == .off ? [.late] : [] }
  static func breaks(_: Law, _ move: Move<Self>) -> Bool { move.e == .late && move.to != .off }
}
@Test func aTimeMayComeFromOutsideAndOnlyThatMayChange() throws {
  #expect(try proof(of: Alive.self).moves == "off on heard @due -> on @due\non @due on heard @due -> on @due\non @due on late -> off")
}
private enum Errand: Machine {
  static let proved = prove(file: "")
  enum State: Finite { case fresh, sending(id: Id, turn: Turn) }
  enum Event: Finite { case attempt(id: Id, turn: Turn), settled(id: Id) }
  enum Job: Finite { case send(id: Id, turn: Turn) }
  enum Law: Finite { case underAnother, older }
  static let start = State.fresh
  static func on(_ s: State, _ e: Event, _ now: Now, _ jobs: inout [Job]) -> State {
    switch (s, e) {
    case (.sending(let id, _), .settled(let of)): return of == id ? .fresh : s
    case (.fresh, .settled): return s
    case (.sending(let id, let last), .attempt(let of, let turn)) where of != id || turn <= last: return s
    case (_, .attempt(let id, let turn)):
      jobs.append(.send(id: id, turn: turn))
      return .sending(id: id, turn: turn)
    }
  }
  static func ignores(_ s: State) -> [Event] {
    s == .fresh ? [.settled(id: .any)] : [.attempt(id: .any, turn: .any), .settled(id: .any)]
  }
  static func breaks(_ law: Law, _ move: Move<Self>) -> Bool {
    guard case .sending(let was, let last) = move.from else { return false }
    return move.jobs.contains { job in
      guard case .send(let id, let turn) = job else { return false }
      return law == .underAnother ? id != was : turn < last
    }
  }
}
@Test func aLawMaySayWhichIdAndTurnAJobHasToName() throws { #expect(try !proof(of: Errand.self).moves.isEmpty) }
