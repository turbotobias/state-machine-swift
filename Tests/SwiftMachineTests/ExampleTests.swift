@testable import Examples
import Foundation
import Testing

@testable import SwiftMachine

@Test func nobodyGetsInLate() throws {
  #expect(try Invite.check(file: Examples.file("Invite")) == """
    new on send -> sent @due + mail
    sent @due on accept -> accepted + welcome
    sent @due on late -> expired
    """)
}
@Test func theNewestTextIsWhatIsKept() throws {
  #expect(try Draft.check(file: Examples.file("Draft")) == """
    empty on wrote ~1 -> saved ~1 + keep
    saved ~1 on wrote ~2 -> saved ~2 + keep
    saved ~1 on clear -> empty
    """)
}
@Test func nobodyPaysForNothingAndNobodySitsForFree() throws {
  #expect(try Order.check(file: Examples.file("Order")) == """
    free unasked on pay #1 -> free unasked + say noSeat
    free unasked on paid #1 -> free unasked + giveBack #1
    free unasked on hold -> held @due unasked
    held @due unasked on pay #1 -> held @due asked #1 + ask #1
    held @due unasked on paid #1 -> held @due unasked + giveBack #1
    held @due unasked on leave -> free unasked
    held @due unasked on late -> free unasked
    held @due asked #1 on pay #1 -> held @due asked #1 + say onItsWay
    held @due asked #1 on pay #2 -> held @due asked #2 again + ask #2
    held @due asked #1 on paid #1 -> sold taken #1
    held @due asked #1 on paid #2 -> sold taken #2
    held @due asked #1 on leave -> held @due asked #1 + say onItsWay
    held @due asked #1 on refused -> held @due unasked
    held @due asked #1 on late -> held @due asked #1
    held @due asked #1 again on pay #1 -> held @due asked #1 again + say onItsWay
    held @due asked #1 again on pay #2 -> held @due asked #1 again + say onItsWay
    held @due asked #1 again on paid #1 -> sold taken #1
    held @due asked #1 again on paid #2 -> sold taken #2
    held @due asked #1 again on leave -> held @due asked #1 again + say onItsWay
    held @due asked #1 again on refused -> held @due unasked
    held @due asked #1 again on late -> held @due asked #1 again
    sold taken #1 on pay #1 -> sold taken #1 + say alreadyPaid
    sold taken #1 on pay #2 -> sold taken #1 + say alreadyPaid
    sold taken #1 on paid #2 -> sold taken #1 + giveBack #2
    sold taken #1 on hold -> sold taken #1 + say alreadyTaken
    sold taken #1 on leave -> free unasked + giveBack #1
    """)
}

private enum Examples { static func file(_ name: String) -> String { #filePath.replacing(#/Tests/.*/#, with: "Examples/\(name).swift") } }

/// A clock that only goes when it is told.
final class Hands: @unchecked Sendable {
  private let lock = NSLock()
  private var time = Date(timeIntervalSince1970: 0)
  var now: Date { lock.withLock { time } }
  func go(_ seconds: Double) { lock.withLock { time += seconds } }
}
extension Kept<Order> {
  /// The bank says yes to everything. Gives what it was asked.
  func bank() async throws -> [String] {
    var asked: [String] = []
    try await tick { id, job, _ in
      guard case .ask(let ask) = job else { return nil }
      asked.append("\(id) \(ask.text)")
      return .paid(receipt: ask)
    }
    return asked
  }
}
@Test func itIsSavedAndDoesWhatItOwes() async throws {
  let orders = Kept<Order>(in: try Rows(":memory:"))
  #expect(try orders.next == nil)
  #expect(try orders.create("seat 1") && !orders.create("seat 1"))
  try orders.send("seat 1", .hold)
  try orders.send("seat 1", .pay(ask: Id("ask 1")))
  #expect(try orders.next == Date(timeIntervalSince1970: 0))
  #expect(try await orders.bank() == ["seat 1 ask 1"])
  #expect(try await orders.bank() == [])
  #expect(try orders.look("seat 1").seat == .sold)
  #expect(throws: Missing(id: "seat 2")) { try orders.look("seat 2") }
}
/// Two seats are paid for, and the bank answers a minute later: with which key was it asked, each time?
private func askedWith() async throws -> [String] {
  let hands = Hands(), orders = Kept<Order>(in: try Rows(":memory:", now: { hands.now }))
  for id in ["seat 1", "seat 2"] {
    try orders.create(id)
    try orders.send(id, .hold)
    try orders.send(id, .pay(ask: Id("ask 1")))
  }
  var keys: [String] = []
  await #expect(throws: Undone.self) {
    try await orders.tick { _, _, key in
      keys.append(key)
      throw CancellationError()
    }
  }
  hands.go(60)
  try await orders.tick { _, job, key in
    guard case .ask(let ask) = job else { return nil }
    keys.append(key)
    return .paid(receipt: ask)
  }
  #expect(try orders.look("seat 2").seat == .sold)
  return keys
}
@Test func aJobIsTriedAgainWithTheSameKeyAndNoOtherHasIt() async throws {
  let keys = try await askedWith(), others = try await askedWith()
  #expect(keys.count == 4 && keys.prefix(2) == keys.suffix(2))
  #expect(Set(keys + others).count == 4)
}
@Test func aJobWithNoAnswerOrOneThatChangesNothingIsDoneOnce() async throws {
  let hands = Hands(), orders = Kept<Order>(in: try Rows(":memory:", now: { hands.now }))
  for id in ["seat 1", "seat 2"] {
    try orders.create(id)
    try orders.send(id, .pay(ask: Id("ask 1")))
  }
  var told: [String] = []
  for _ in 0..<2 {
    try await orders.tick { id, _, _ in
      told.append(id)
      return id == "seat 1" ? .refused : nil
    }
    hands.go(60)
  }
  #expect(told == ["seat 1", "seat 2"])
}
@Test func aHoldRunsOutByItself() async throws {
  let hands = Hands(), rows = try Rows(":memory:", now: { hands.now }), orders = Kept<Order>(in: rows)
  try orders.create("seat 1")
  try orders.send("seat 1", .hold)
  #expect(try orders.next == Date(timeIntervalSince1970: 15 * 60))
  hands.go(15 * 60)
  _ = try await orders.bank()
  let row = try rows.run([Ask(sql: "select row, due from orders_rows", values: [])])[0]
  #expect(row == [[.text(#"{"seat":{"_tag":"free"},"charge":{"_tag":"unasked"}}"#), .none]])
}
@Test func oneThatCannotBeOpenedStopsNothingElseAndIsTold() async throws {
  let rows = try Rows(":memory:"), orders = Kept<Order>(in: rows)
  // Sold, and never paid.
  let text = #"{"seat":{"_tag":"sold"},"charge":{"_tag":"unasked"}}"#, job = #"{"_tag":"ask","_0":"x"}"#
  try orders.create("seat 1")
  try orders.send("seat 1", .hold)
  _ = try rows.run([
    Ask(sql: "insert into orders_rows values ('bad', 0, ?1, 0)", values: [.text(text)]),
    Ask(sql: "insert into orders_jobs (id, job) values ('bad', ?1), ('bad', 'x')", values: [.text(job)]),
  ])
  try orders.send("seat 1", .pay(ask: Id("ask 1")))
  do {
    _ = try await orders.bank()
    Issue.record("nothing is told")
  } catch let undone as Undone {
    #expect(undone.left.map { "\($0.id) \($0.what) \($0.why)" } == [
      "bad its time has come \(Unknown(text: text))", "bad \(job) \(Unknown(text: text))", "bad x \(Unknown(text: "x"))",
    ])
  }
  #expect(try orders.look("seat 1").seat == .sold)
}
@Test func whereItIsHeldWithNothingSaved() throws {
  var seat = Order.proved.hold()
  let start = Date(timeIntervalSince1970: 0), late = start + 15 * 60
  #expect(seat.hear(.hold, at: start) == [])
  #expect(seat.due == late)
  // Too late: it ran out first, and only then was it told.
  #expect(seat.hear(.pay(ask: Id("ask 1")), at: late) == [.say(.noSeat)])
  #expect(seat.state.seat == .free)
  var again = try Order.proved.open(seat.text)
  #expect(again.state == seat.state && again.hear(.hold, at: late) == [])
  #expect(throws: Unknown(text: "{}")) { try Order.proved.open("{}") }
  let more = String(seat.text.dropLast()) + #","x":1}"#
  #expect(throws: Unknown(text: more)) { try Order.proved.open(more) }
}
@MainActor @Test func oneThatAScreenShowsWakesByItself() async throws {
  let hands = Hands()
  var slept: [TimeInterval] = []
  var wakes: [CheckedContinuation<Void, Never>] = []
  let seat = Live<Order>(now: { hands.now }, sleep: { time in
    slept.append(time)
    await withCheckedContinuation { wakes.append($0) }
  })
  var did: [Order.Job] = []
  // It tells it something while it does a job: that comes after.
  seat.work = { [weak seat] job in
    did.append(job)
    if case .ask(let ask) = job { seat?.hear(.paid(receipt: ask)) }
  }
  seat.hear(.hold)
  while wakes.count < 1 { await Task.yield() }
  hands.go(15 * 60)
  wakes[0].resume()
  while seat.state.seat != .free { await Task.yield() }
  seat.hear(.hold)
  seat.hear(.pay(ask: Id("1")))
  #expect(seat.state == Order.State(seat: .sold, charge: .taken(receipt: Id("1"))))
  #expect(did == [.ask(Id("1"))] && slept.first == 15 * 60)
  for one in wakes.dropFirst() { one.resume() }
}
@MainActor @Test func aClockThatIsSetBackPutsNothingOff() async throws {
  let hands = Hands()
  var slept: [TimeInterval] = []
  let seat = Live<Order>(work: { _ in }, now: { hands.now }, sleep: { time in
    slept.append(time)
    await Task.yield()
    hands.go(slept.count == 1 ? time - 60 * 60 : time)
  })
  seat.hear(.hold)
  for _ in 0..<100 where seat.state.seat != .free { await Task.yield() }
  #expect(seat.state.seat == .free)
  seat.hear(.hold)
  for _ in 0..<100 where seat.state.seat != .free { await Task.yield() }
  #expect(seat.state.seat == .free)
  #expect(slept == [15 * 60, 15 * 60])
}
@Test func aTimeIsTheSameWhenItComesBack() {
  let lost = stride(from: 1_500_000_000_000.0, to: 2_500_000_000_000, by: 99_999_989).filter { ms in
    let due = Due(Date(timeIntervalSince1970: ms / 1000))
    return Due(due.date) != due || due.date != Date(timeIntervalSince1970: ms / 1000)
  }
  #expect(lost == [])
}
@MainActor @Test func whatIsPutOffBeforeItIsWaitedForAsksForNoSleep() async throws {
  var slept: [TimeInterval] = []
  let seat = Live<Order>(work: { _ in }, now: { Date(timeIntervalSince1970: 0) }, sleep: { time in
    slept.append(time)
    try await Task.sleep(for: .seconds(60))
  })
  seat.hear(.hold)
  seat.hear(.leave)
  for _ in 0..<100 { await Task.yield() }
  #expect(seat.state.seat == .free && slept == [])
}
@MainActor @Test func whatHasComeIsNotWaitedFor() async throws {
  var slept = 0
  var held = Pair.proved.hold()
  held.hear(.b, at: Date(timeIntervalSince1970: 0))
  let pair = Live<Pair>(held, work: { _ in }, now: { Date(timeIntervalSince1970: 30) }, sleep: { _ in slept += 1 })
  for _ in 0..<100 where pair.state.b != .asked { await Task.yield() }
  #expect(pair.state.b == .asked && slept == 0)
}
@MainActor @Test func whatItDoesWhenItWakesIsNotCancelled() async throws {
  var cancelled: [Bool] = []
  let pair = Live<Pair>(work: { _ in cancelled.append(Task.isCancelled) }, sleep: { _ in })
  pair.hear(.b)
  for _ in 0..<100 where cancelled.isEmpty { await Task.yield() }
  #expect(cancelled == [false])
}
@MainActor @Test func jobsAreDoneInTheOrderTheyCame() throws {
  var did: [Order.Job] = []
  let seat = Live<Order>(now: { Date(timeIntervalSince1970: 0) }, sleep: { _ in throw CancellationError() })
  seat.work = { [weak seat] job in
    if case .ask = job { seat?.hear(.leave) }
    did.append(job)
  }
  seat.hear(.hold)
  seat.hear(.pay(ask: Id("1")))
  #expect(did == [.ask(Id("1")), .say(.onItsWay)])
}

@Test func theReadmeShowsThisMachine() throws {
  let readme = try String(contentsOfFile: #filePath.replacing(#/Tests/.*/#, with: "README.md"), encoding: .utf8)
  let invite = try String(contentsOfFile: Examples.file("Invite"), encoding: .utf8)
  #expect(readme.contains("```swift\n\(invite)```"))
}
