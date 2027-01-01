/// What a machine that was proved can do: run here, or be saved and run anywhere.
import Foundation
import Observation
import os

extension Machine {
  /// `static let proved = prove()`, in the file that the machine is written in. In a debug build and in a test it tries every
  /// event in every state it can come to, before the first one runs. What is released was tried there, and starts at once.
  #if DEBUG
    public static func prove(file: String = #filePath) -> Proved<Self> {
      do { return Proved(kinds: try told(in: file).kinds) } catch { fatalError("\(Self.self): \(error)") }
    }
    /// The same in a test. Throws what is wrong and the shortest way there, or gives every move there is and the jobs it owes,
    /// such as `held asked #1 on paid #2 -> sold taken #2 + thank #2`: keep them in the test, one on each line, so that a
    /// change to one is seen.
    public static func check(file: String = #filePath) throws -> String { try told(in: file).moves }
    private static func told(in file: String) throws -> Proof<Self> {
      try onlyWhatItIsTold(Self.self, in: file)
      return try proof(of: Self.self)
    }
  #else
    // Nor does it say where it was written.
    public static func prove() -> Proved<Self> {
      // Its proof found every state that it can come to in `saved`, so what is of no such kind can not be.
      let states = (Self.self as? any SavedMachine.Type)?.saved.states
      return Proved(kinds: states.map { Set($0.compactMap { SwiftMachine.open(State.self, $0) }.compactMap { try? Seen($0).kind }) })
    }
    public static func check() throws -> String { try proof(of: Self.self).moves }
  #endif
}

/// That is nothing that this machine can be, or can owe.
public struct Unknown: Error, Equatable { public let text: String }

/// Only `prove` makes one.
public struct Proved<M: Machine>: Sendable {
  /// Every kind of state that it can come to, when that is known.
  let kinds: Set<String>?
  public func hold() -> Held<M> { Held(state: M.start, proved: self) }
  /// One that was kept as `text`, when it is something this machine can be.
  public func open(_ text: String) throws(Unknown) -> Held<M> {
    guard let state = SwiftMachine.open(M.State.self, text), knows(state) else { throw Unknown(text: text) }
    return Held(state: state, proved: self)
  }

  private func knows(_ s: M.State) -> Bool { kinds.map { all in (try? Seen(s)).map { all.contains($0.kind) } ?? false } ?? true }
  /// The one place where a machine moves. What was not proved does not happen: it stops here, before anything is kept.
  func run(_ from: M.State, _ e: M.Event?, _ now: Date) throws(Unknown) -> (to: M.State, jobs: [M.Job]) {
    var jobs: [M.Job] = []
    func tell(_ s: M.State, _ e: M.Event) throws(Unknown) -> M.State {
      var own: [M.Job] = []
      let to = M.on(s, e, Now(ms: now.ms, stopped: false), &own)
      guard knows(to) else { throw Unknown(text: "\(to)") }
      jobs += own
      return to
    }
    var s = from
    while let (time, late) = M.first(s), time.ms <= now.ms { s = try tell(s, late) }
    if let e { s = try tell(s, e) }
    return (s, jobs)
  }
}

/// One that runs, for whoever holds it: an actor, a view, a loop. Only its events change it.
public struct Held<M: Machine>: Sendable {
  public private(set) var state: M.State
  let proved: Proved<M>
  init(state: M.State, proved: Proved<M>) { (self.state, self.proved) = (state, proved) }
  /// When to call `wake`.
  public var due: Date? { M.first(state)?.0.date }
  /// To keep it, for `open`.
  public var text: String { (try? apart(state)).map(json) ?? "" }
  /// All whose time has come, in order, and then `e`. Gives the jobs to do.
  @discardableResult public mutating func hear(_ e: M.Event, at now: Date = Date()) -> [M.Job] { move(e, now) }
  /// All whose time has come, in order. Gives the jobs to do. Call it at `due`.
  @discardableResult public mutating func wake(at now: Date = Date()) -> [M.Job] { move(nil, now) }

  private mutating func move(_ e: M.Event?, _ now: Date) -> [M.Job] {
    do {
      let (to, jobs) = try proved.run(state, e, now)
      state = to
      return jobs
    } catch {
      // It reads something that it was not told: it says another thing here than when it was proved.
      Logger(subsystem: "swift-machine", category: "\(M.self)").fault("it would be \(error.text), which was never proved")
      assertionFailure("\(M.self) would be \(error.text), which was never proved")
      return []
    }
  }
}

/// One that a screen shows. It wakes by itself when its time comes, and hands out its jobs, one after the other.
@MainActor @Observable
public final class Live<M: Machine> {
  public private(set) var state: M.State
  /// Does one job, or starts it. What comes of it is an event: `hear` it. Set it before the first event.
  @ObservationIgnored public var work: (M.Job) -> Void
  @ObservationIgnored private var held: Held<M>
  @ObservationIgnored private var owed: [M.Job] = []
  @ObservationIgnored private var working = false
  @ObservationIgnored private var alarm: (due: Date, task: Task<Void, Never>)?
  @ObservationIgnored private let clock: () -> Date
  /// It never goes back. Somebody sets the clock, and what comes in a minute would come an hour and a minute later.
  @ObservationIgnored private var latest = Date.distantPast
  @ObservationIgnored private let sleep: @MainActor (TimeInterval) async throws -> Void

  public init(
    _ held: Held<M> = M.proved.hold(), work: @escaping (M.Job) -> Void = { assertionFailure("nobody does \($0)") },
    now: @escaping () -> Date = { Date() },
    sleep: @escaping @MainActor (TimeInterval) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }
  ) {
    (self.held, state, clock, self.sleep, self.work) = (held, held.state, now, sleep, work)
    set()
  }
  deinit { alarm?.task.cancel() }

  /// To keep it, for `open`.
  public var text: String { held.text }
  public func hear(_ e: M.Event) { moved(held.hear(e, at: now())) }
  public func wake() { moved(held.wake(at: now())) }

  private func now() -> Date {
    latest = max(latest, clock())
    return latest
  }
  private func moved(_ jobs: [M.Job]) {
    if state != held.state { state = held.state }
    set()
    owed += jobs
    // One that is told something while it does a job does that one first.
    guard !working else { return }
    working = true
    defer { working = false }
    while !owed.isEmpty { work(owed.removeFirst()) }
  }
  private func set() {
    guard held.due != alarm?.due else { return }
    alarm?.task.cancel()
    alarm = held.due.map { due in
      let left = max(0, due.timeIntervalSince(now()))
      return (due, Task { [weak self, sleep] in
        guard !Task.isCancelled else { return }
        if left > 0 { do { try await sleep(left) } catch { return } }
        guard !Task.isCancelled, let self else { return }
        self.alarm = nil
        self.latest = max(self.latest, due)
        self.wake()
      })
    }
  }
}
