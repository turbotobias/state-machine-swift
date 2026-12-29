/// What only goes wrong while it runs, or that nobody would write on purpose.
import Foundation
import Testing

@testable import StateMachine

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
  try await pairs.tick { id, _ in
    did.append(id)
    // Another one comes by meanwhile: what is being done is not done twice.
    try await pairs.tick { id, _ in
      did.append(id)
      return .didA
    }
    return .didA
  }
  #expect(did == ["x", "y"])
}
