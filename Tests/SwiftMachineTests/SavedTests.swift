/// The code that saves, run in every order that programs can take turns, with any of them dying anywhere.
import Foundation
import Testing

@testable import SwiftMachine

private enum Program: String { case tellsA, tellsB, ticks }
private struct Running: Hashable {
  let program: Program
  /// What the tables and the world said to it, so that it can be brought back to where it was.
  var said: [[[[Value]]]] = [], ended = false, died = false
}
private struct World: Hashable {
  var kept: [[[Value]]], did: [String] = []
  /// Each job that was done, and with which key.
  var keys: [[String]] = []
  var now = 0, all: [Running]
  /// The keys are others each time, and it is the same world.
  var plain: World {
    func plain(_ all: [[[Value]]]) -> [[[Value]]] {
      all.map { $0.map { $0.map { if let text = $0.text, text.utf8.count == 32, text.allSatisfy(\.isHexDigit) { .text("a key") } else { $0 } } } }
    }
    var w = self
    (w.kept, w.keys) = (plain(kept), [])
    for i in all.indices { w.all[i].said = all[i].said.map(plain) }
    return w
  }
}
/// What is never so, not even for a moment.
private func never(_ w: World) throws -> String? {
  let state = try w.kept[0].first.flatMap { $0[2].text }.map { try Pair.proved.open($0).state }
  let owed = w.kept[1].compactMap { $0[3].text }.joined()
  if state?.a == .yes && owed.contains("doA") || state?.b == .yes && owed.contains("doB") { return "a job is still owed when its answer is saved" }
  // A key is of one job, and a job has one key.
  let differ = w.keys.contains { one in w.keys.contains { (one[0] == $0[0]) != (one[1] == $0[1]) } }
  return differ ? "a key is not the same each time, or is of two jobs" : nil
}
private let tables = ["pairs_rows", "pairs_jobs", "sqlite_sequence"]

/// A database with that in it.
private func database(_ kept: [[[Value]]], _ now: Int) throws -> Rows {
  let rows = try Rows(":memory:", now: { Date(timeIntervalSince1970: Double(now)) })
  _ = try Kept<Pair>(in: rows).next
  _ = try rows.run(zip(tables, kept).flatMap { table, all in
    all.map { row in Ask(sql: "insert into \(table) values (\(row.indices.map { "?\($0 + 1)" }.joined(separator: ",")))", values: row) }
  })
  return rows
}
private func contents(_ rows: Rows) throws -> [[[Value]]] {
  try rows.run(tables.map { Ask(sql: "select * from \($0) order by 1", values: []) })
}
private struct Stopped: Error {}
/// Says again what was said to it, then lets it do one thing more, and stops it there.
private final class Again: @unchecked Sendable {
  var said: [[[[Value]]]], at = 0, did: [String], keys: [[String]]
  let been: Int
  init(_ said: [[[[Value]]]], _ w: World) { (self.said, did, keys, been) = (said, w.did, w.keys, said.count) }
  func next(_ act: () throws -> [[[Value]]]) throws -> [[[Value]]] {
    if at == been, said.count == been { said.append(try act()) }
    guard at < said.count else { throw Down(description: "stopped") }
    at += 1
    return said[at - 1]
  }
}
private func oneMore(_ w: World, _ i: Int) async throws -> World {
  let real = try database(w.kept, w.now), one = w.all[i], again = Again(one.said, w)
  let pairs = Kept<Pair>(in: Rows(now: real.now) { all in try again.next { try real.run(all) } })
  var w = w
  do {
    switch one.program {
    case .tellsA: try pairs.send("x", .a)
    case .tellsB: try pairs.send("x", .b)
    case .ticks:
      try await pairs.tick { _, job, key in
        _ = try again.next {
          again.did.append("\(job)")
          again.keys.append(["\(job)", key])
          return []
        }
        return job == .doA ? .didA : .didB
      }
    }
    w.all[i].ended = true
  } catch let why as Down where why.description == "stopped" {}
  w.all[i].said = again.said
  (w.kept, w.did, w.keys) = (try contents(real), again.did, again.keys)
  #expect(try never(w) == nil, "\(w)")
  return w
}
/// It comes by, with nobody in its way.
private func alone(_ w: World, _ program: Program) async throws -> World {
  var c = w
  c.all = [Running(program: program)]
  while !c.all[0].ended { c = try await oneMore(c, 0) }
  return c
}
/// Everybody has gone. One more comes by, twice, a minute apart, with nobody in its way: is all as it was promised?
private func afterwards(_ w: World) async throws -> String? {
  var c = w
  for _ in 0..<2 {
    c.now += 60
    c = try await alone(c, .ticks)
  }
  let state = try Kept<Pair>(in: database(c.kept, c.now)).look("x")
  func told(_ program: Program) -> Bool { w.all.contains { $0.ended && $0.program == program } }
  if !c.kept[1].isEmpty { return "a job is never done" }
  if told(.tellsA) && state.a == .no || told(.tellsB) && state.b == .no { return "it said that it was saved, and it was not" }
  if state.b.like(.waits(until: .any)) { return "its time came, and nobody noticed" }
  if state.a == .asked || state.b == .asked { return "a job is lost" }
  if !w.all.contains(where: { $0.program == .ticks }), Set(c.did).count != c.did.count { return "a job is owed twice" }
  if c.did.contains("doA") != (state.a == .yes) || c.did.contains("doB") != (state.b == .yes) { return "a job was done for what never happened" }
  return nil
}
/// Every order in which they can go on and die, after some have come by.
private func crowd(_ programs: [Program], after before: [Program] = []) async throws -> Int {
  let rows = try database([], 0)
  try Kept<Pair>(in: rows).create("x")
  var first = World(kept: try contents(rows), all: [])
  for one in before { first = try await alone(first, one) }
  first.all = programs.map { Running(program: $0) }
  var all = [first], known = Set(all.map(\.plain)), at = 0
  while at < all.count {
    let w = all[at]
    at += 1
    var next: [World] = []
    if w.now == 0 {
      var later = w
      later.now = 60
      next.append(later)
    }
    let alive = w.all.indices.filter { !w.all[$0].ended && !w.all[$0].died }
    if alive.isEmpty { #expect(try await afterwards(w) == nil, "\(w)") }
    for i in alive {
      next.append(try await oneMore(w, i))
      var dead = w
      dead.all[i].died = true
      next.append(dead)
    }
    for one in next where known.insert(one.plain).inserted { all.append(one) }
  }
  return all.count
}
@Test func twoTellItSomethingAndEitherDiesAnywhere() async throws { #expect(try await crowd([.tellsA, .tellsB]) > 20) }
@Test func twoTellItTheSame() async throws { #expect(try await crowd([.tellsA, .tellsA]) > 20) }
@Test func oneTellsItSomethingWhileAnotherDoesTheJobs() async throws { #expect(try await crowd([.tellsA, .ticks]) > 20) }
@Test func oneDoesAJobWhileAnotherTellsItSomething() async throws { #expect(try await crowd([.tellsB, .ticks], after: [.tellsA]) > 20) }
@Test func oneTellsItToWaitWhileAnotherDoesWhatHasCome() async throws { #expect(try await crowd([.tellsB, .ticks]) > 20) }
@Test func twoDoTheJobs() async throws { #expect(try await crowd([.tellsA, .ticks, .ticks]) > 20) }
@Test func twoDoWhatHasCome() async throws { #expect(try await crowd([.tellsB, .ticks, .ticks]) > 20) }
