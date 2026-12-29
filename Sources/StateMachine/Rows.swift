/// Saving: a row for each, and the jobs it still owes, kept in the same breath, in the SQLite that every Apple system has.
import Foundation
import SQLite3

/// It was not reached, or its answer was lost. Tell it again: what was saved already changes nothing.
public struct Down: Error, Equatable, CustomStringConvertible { public let description: String }
/// There is no row by that id.
public struct Missing: Error, Equatable { public let id: String }
/// What is still to do, and why. Each comes again in a minute.
public struct Undone: Error { public let left: [(id: String, what: String, why: any Error)] }

enum Value: Hashable, Sendable {
  case none, number(Int64), text(String)
  var number: Int64? { if case .number(let number) = self { number } else { nil } }
  var text: String? { if case .text(let text) = self { text } else { nil } }
}
struct Ask { let sql: String, values: [Value] }

/// Where rows are: `try Rows("rows.db")`, or `":memory:"` in a test. Any number of programs may share one file.
public struct Rows: Sendable {
  /// Runs all of them in one transaction, in order, and gives the rows of each.
  let run: @Sendable ([Ask]) throws -> [[[Value]]]
  let now: @Sendable () -> Date
  public init(_ path: String, now: @escaping @Sendable () -> Date = { Date() }) throws {
    let file = try File(path)
    self.init(now: now) { try file.run($0) }
  }
  init(now: @escaping @Sendable () -> Date, run: @escaping @Sendable ([Ask]) throws -> [[[Value]]]) { (self.now, self.run) = (now, run) }
}

/// One file, and one that asks it at a time.
private final class File: @unchecked Sendable {
  private var db: OpaquePointer?
  private let turn = NSLock()
  init(_ path: String) throws {
    let opened = sqlite3_open_v2(path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil)
    guard opened == SQLITE_OK else {
      defer { sqlite3_close_v2(db) }
      throw down()
    }
    // It waits for its turn, and is on the disk before it answers.
    sqlite3_busy_timeout(db, 20_000)
    for sql in ["pragma synchronous = full", "pragma fullfsync = on"] { _ = try ask(Ask(sql: sql, values: [])) }
  }
  deinit { sqlite3_close_v2(db) }

  func run(_ all: [Ask]) throws -> [[[Value]]] {
    turn.lock()
    defer { turn.unlock() }
    _ = try ask(Ask(sql: "begin immediate", values: []))
    do {
      let said = try all.map(ask)
      _ = try ask(Ask(sql: "commit", values: []))
      return said
    } catch {
      _ = try? ask(Ask(sql: "rollback", values: []))
      throw error
    }
  }
  private func down() -> Down { Down(description: String(cString: sqlite3_errmsg(db))) }
  private func ask(_ it: Ask) throws -> [[Value]] {
    var one: OpaquePointer?
    defer { sqlite3_finalize(one) }
    guard sqlite3_prepare_v2(db, it.sql, -1, &one, nil) == SQLITE_OK else { throw down() }
    for (i, value) in it.values.enumerated() {
      let at = Int32(i + 1)
      let bound = switch value {
      case .none: sqlite3_bind_null(one, at)
      case .number(let number): sqlite3_bind_int64(one, at, number)
      case .text(let text): sqlite3_bind_text(one, at, text, Int32(text.utf8.count), unsafeBitCast(-1, to: sqlite3_destructor_type.self))
      }
      guard bound == SQLITE_OK else { throw down() }
    }
    var rows: [[Value]] = []
    while true {
      switch sqlite3_step(one) {
      case SQLITE_ROW:
        rows.append((0..<sqlite3_column_count(one)).map { i in
          switch sqlite3_column_type(one, i) {
          case SQLITE_INTEGER: .number(sqlite3_column_int64(one, i))
          case SQLITE_TEXT:
            .text(String(decoding: UnsafeRawBufferPointer(start: sqlite3_column_text(one, i), count: Int(sqlite3_column_bytes(one, i))), as: UTF8.self))
          default: .none
          }
        })
      case SQLITE_DONE: return rows
      default: throw down()
      }
    }
  }
}

/// Every one of a machine that is saved, by its id. Each `throws` is `Down`, `Missing`, `Unknown` or `Undone`.
public struct Kept<M: SavedMachine>: Sendable {
  private let rows: Rows, t = M.saved.table, proved = M.proved
  public init(in rows: Rows) { self.rows = rows }

  /// A new one. Says whether there was none by that id.
  @discardableResult public func create(_ id: String) throws -> Bool { try save(id, nil, M.start, []) }
  /// Tells it something, after everything whose time has come. Gives what it is then.
  @discardableResult public func send(_ id: String, _ e: M.Event) throws -> M.State { try turn(id, e) }
  /// What it is now, after everything whose time has come.
  public func look(_ id: String) throws -> M.State { try turn(id, nil) }
  /// When to call `tick`: when the first deadline or job of all of them comes.
  public var next: Date? {
    get throws {
      let at = try run("select min(at) as at from (select min(due) as at from \(t)_rows union all select min(at) from \(t)_jobs)")
      return at.first?.first?.number.map { Date(timeIntervalSince1970: Double($0) / 1000) }
    }
  }
  /// Everything whose time has come: deadlines, and then the jobs, the oldest first. `work` does one, and gives the event that
  /// comes of it, if any does. When it fails, nobody knows, and it is done again: so give its id to whoever does it. What can
  /// not be opened stops nothing else, and is told at the end. Call it at `next`, and after a `send` whose job should not wait.
  public func tick(isolation: isolated (any Actor)? = #isolation, _ work: (String, M.Job) async throws -> M.Event?) async throws {
    var left: [(id: String, what: String, why: any Error)] = []
    let minute: Int64 = 60_000, come = rows.now().ms
    let late = "update \(t)_rows set due = ?2 where id = (select id from \(t)_rows where due <= ?1 order by due, id limit 1) returning id"
    while let id = try run(late, .number(come), .number(come + minute)).first?.first?.text {
      // Only when nothing can be reached does it all stop.
      do { _ = try look(id) } catch let why as Down { throw why } catch { left.append((id, "its time has come", error)) }
    }
    while true {
      let now = rows.now().ms
      let take = "update \(t)_jobs set at = ?2 where n = (select n from \(t)_jobs where at <= ?1 order by at, n limit 1) returning n, id, job"
      guard let owed = try run(take, .number(now), .number(now + minute)).first else { break }
      guard owed.count == 3, let id = owed[1].text, let text = owed[2].text else { throw Down(description: "a job without an id") }
      do {
        guard let job = open(M.Job.self, text) else { throw Unknown(text: text) }
        if let e = try await work(id, job) { try send(id, e) }
        _ = try run("delete from \(t)_jobs where n = ?1", owed[0])
      } catch let why as Down { throw why } catch { left.append((id, text, error)) }
    }
    if !left.isEmpty { throw Undone(left: left) }
  }

  /// First it makes the tables that are not there.
  private func ask(_ all: [Ask]) throws -> [[[Value]]] {
    let tables = [
      "create table if not exists \(t)_rows (id text primary key not null, revision integer not null, row text not null, due integer)",
      "create index if not exists \(t)_rows_due on \(t)_rows (due) where due is not null",
      "create table if not exists \(t)_jobs (n integer primary key autoincrement, id text not null, job text not null, at integer not null default 0)",
      "create index if not exists \(t)_jobs_at on \(t)_jobs (at, n)",
    ]
    return Array(try rows.run(tables.map { Ask(sql: $0, values: []) } + all).dropFirst(tables.count))
  }
  private func run(_ sql: String, _ values: Value...) throws -> [[Value]] { try ask([Ask(sql: sql, values: values)]).first ?? [] }
  /// Writes the row and adds the jobs, when the row is still as it was read: none, or that revision. Says whether it did.
  private func save(_ id: String, _ was: Int64?, _ to: M.State, _ jobs: [M.Job]) throws -> Bool {
    let due = M.first(to).map { Value.number($0.0.ms) } ?? .none
    let row: [Value] = [.text(id), .text(json(try apart(to))), due]
    let first = if let was {
      Ask(sql: "update \(t)_rows set row = ?2, due = ?3, revision = revision + 1 where id = ?1 and revision = ?4 returning id", values: row + [.number(was)])
    } else {
      Ask(sql: "insert into \(t)_rows (id, row, due, revision) values (?1, ?2, ?3, 0) on conflict do nothing returning id", values: row)
    }
    // It goes in only when the one before it did, and the first only with the row.
    let owe = "insert into \(t)_jobs (id, job) select ?1, ?2 where changes() > 0"
    let said = try ask([first] + jobs.map { Ask(sql: owe, values: [.text(id), .text(json(try apart($0)))]) })
    return said.first?.isEmpty == false
  }
  /// Reads, moves and saves, again from the start when somebody else was first.
  private func turn(_ id: String, _ e: M.Event?) throws -> M.State {
    let tries = 20
    for _ in 0..<tries {
      guard let row = try run("select revision, row from \(t)_rows where id = ?1", .text(id)).first else { throw Missing(id: id) }
      guard row.count == 2, let revision = row[0].number, let text = row[1].text else { throw Down(description: "a row without a revision") }
      let from = try proved.open(text)
      let (to, jobs) = try proved.run(from.state, e, rows.now())
      if to == from.state, jobs.isEmpty { return to }
      if try save(id, revision, to, jobs) { return to }
    }
    throw Down(description: "\(tries) others were first")
  }
}
