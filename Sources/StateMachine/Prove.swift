/// The proof: every event in every state there is, every law, and nothing left unsaid.
import Foundation

/// Everything there is, from `starts` and on, the nearest first. `next` says what each leads to, or refuses it: then the steps
/// that led there are told.
func explore<Node>(_ starts: [Node], key: (Node) throws -> String, next: (Node) throws -> [(step: String, to: Node)]) throws -> [Node] {
  var known: Set<String> = [], all: [(node: Node, way: [String])] = []
  func see(_ node: Node, _ way: [String]) throws { if known.insert(try key(node)).inserted { all.append((node, way)) } }
  for node in starts { try see(node, []) }
  var at = 0
  while at < all.count {
    let (node, way) = all[at]
    do { for (step, to) in try next(node) { try see(to, way + [step]) } } catch {
      throw way.isEmpty ? error : Wrong("\(error), after \(way.joined(separator: "; "))")
    }
    at += 1
  }
  return all.map(\.node)
}

/// All that is asked of a value, once.
struct Seen<A: Finite> {
  let one: A, words: [String], json: String, met: [Case]
  init(_ one: A) throws {
    let tree = try StateMachine.apart(one)
    var met: [Case] = []
    (self.one, words, json) = (one, StateMachine.words(tree) { met.append($0) }, StateMachine.json(tree))
    self.met = met
  }
  /// The same for two that differ only in which ids and turns they hold.
  var kind: String { renamed(words).joined(separator: "\n") }
}
/// The same, with something else in the place of what it holds.
private func with<A: Finite>(_ one: A, _ other: (Tree) -> Tree) throws -> A {
  func each(_ tree: Tree) -> Tree {
    guard case .all(let tag, let of, let fields) = tree else { return other(tree) }
    return .all(tag: tag, of: of, fields.map { Field(name: $0.name, held: each($0.held)) })
  }
  return try together(A.self, each(try StateMachine.apart(one)))
}
/// The same, when every time is one.
private func stopped<A: Finite>(_ one: A) throws -> A {
  try with(one) { if case .due = $0 { .due(0) } else { $0 } }
}

/// One event in one state, and what comes of it.
private struct Answer<M: Machine> {
  let move: Move<M>, from: Seen<M.State>, on: Seen<M.Event>, to: Seen<M.State>, jobs: [Seen<M.Job>]
  let nothing: Bool, then: String
  /// Whether it is another state, and not only a later time.
  var movesOn: Bool { to.words != from.words }
}
/// What it becomes, and what it owes for that.
private func says<S, J>(_ to: Seen<S>, _ jobs: [Seen<J>]) -> [String] { to.words + jobs.flatMap { ["+"] + $0.words } }

/// What the proof found.
struct Proof<M: Machine>: Sendable {
  let moves: String, kinds: Set<String>
}
/// Tries every event in every state it can come to.
func proof<M: Machine>(of _: M.Type) throws -> Proof<M> {
  let watch = Watch()
  return try Watch.$on.withValue(watch) {
    let proof = try tried(M.self, watch)
    if let saw = watch.saw { throw Wrong(saw) }
    return proof
  }
}
private func tried<M: Machine>(_: M.Type, _ watch: Watch) throws -> Proof<M> {
  let shapes = try Picks.all(M.State.self, .one, most: 100_000).map(Seen.init)
  let happens = try Picks.all(M.Event.self, .one, most: 5_000).map(Seen.init)
  func most<A>(_ all: [Seen<A>], _ is_: (String) -> Bool) -> Int { all.map { $0.words.filter(is_).count }.max() ?? 0 }
  // A machine can only ask whether two ids are the same, and which of two turns is newer. So a state holds the first ids there
  // are, and its turns have room before, between and after them for all that an event brings. That is every way there is.
  let (ids, turns) = ((most(shapes, isId), most(happens, isId)), (most(shapes, isTurn), most(happens, isTurn)))
  let room = turns.1 + 1
  let all_ = Tried(ids: max(2, ids.0 + ids.1), turns: Array(1...Int64(max(2, (turns.0 + 1) * room - 1))))
  func placed(_ s: Seen<M.State>) throws -> Seen<M.State> {
    var been: [String] = []
    let order = Set(s.words.filter(isTurn)).compactMap { Int64($0.dropFirst()) }.sorted()
    return try Seen(with(s.one) { held in
      switch held {
      case .id(let id):
        if !been.contains(id) { been.append(id) }
        return .id(letter(been.firstIndex(of: id) ?? 0))
      case .turn(let turn): return .turn(Int64(((order.firstIndex(of: turn) ?? 0) + 1) * room))
      default: return held
      }
    })
  }
  let events = try Picks.all(M.Event.self, all_, most: 5_000).map(Seen.init)
  let stills = try events.map { try stopped($0.one) }
  let laws = try Picks.all(M.Law.self, .one, most: 1_000).map(Seen.init)
  let owes = try Picks.all(M.Job.self, .one, most: 5_000).map(Seen.init)
  guard cases(M.Event.self) != nil else { throw Wrong("an event has to be an enum") }
  func apart<A>(_ all: [Seen<A>]) throws {
    var known: [[String]: String] = [:]
    for one in all {
      guard let other = known.updateValue(one.json, forKey: one.words) else { continue }
      throw Wrong(other == one.json ? "\(other) opens as something else than what was saved" : "\(other) and \(one.json) look the same")
    }
  }
  try apart(shapes)
  try apart(happens)
  try apart(owes)

  func ask(_ s: M.State, _ e: M.Event, _ now: Now) throws -> (to: M.State, jobs: [M.Job]) {
    var jobs: [M.Job] = []
    let to = M.on(s, e, now, &jobs)
    if let saw = watch.saw { throw Wrong(saw) }
    return (to, jobs)
  }
  /// Each value is taken apart once.
  var places: [M.State: Seen<M.State>] = [:], tasks: [M.Job: Seen<M.Job>] = [:]
  func seen(_ one: M.State) throws -> Seen<M.State> {
    if let known = places[one] { return known }
    let seen = try Seen(one)
    places[one] = seen
    return seen
  }
  func seen(_ all: [M.Job]) throws -> [Seen<M.Job>] {
    try all.map { one in
      if let known = tasks[one] { return known }
      let seen = try Seen(one)
      tasks[one] = seen
      return seen
    }
  }
  /// Asked again a minute later, and when all times are one: it has to say the same.
  func move(_ from: Seen<M.State>, _ e: Seen<M.Event>, _ still: (M.State, M.Event)) throws -> Answer<M> {
    let one = try ask(from.one, e.one, Now(ms: 0, stopped: false))
    let again = try ask(from.one, e.one, Now(ms: 60_000, stopped: false))
    let third = try ask(still.0, still.1, Now(ms: 0, stopped: true))
    func says(_ it: (to: M.State, jobs: [M.Job])) throws -> [String] { try StateMachine.says(seen(it.to), seen(it.jobs)) }
    let then = try says(one)
    guard try then == says(again), try then == says(third) else {
      throw Wrong("on \(said(e.words)) \(said(from.words)) says something else when it is asked again")
    }
    return Answer(
      move: Move(from: from.one, e: e.one, to: one.to, jobs: one.jobs), from: from, on: e, to: try seen(one.to), jobs: try seen(one.jobs),
      nothing: again.jobs.isEmpty && again.to == from.one, then: then.joined(separator: "\n"))
  }
  /// The moves where an id or a turn in the event makes no difference: with any other in its place it goes the same way.
  func forAny(_ all: [Answer<M>]) -> Set<Int> {
    var same: Set<Int> = []
    for i in 0..<(all.map(\.on.words.count).max() ?? 0) {
      var alike: [[String]: [Int]] = [:]
      for (at, one) in all.enumerated() where i < one.on.words.count && (isId(one.on.words[i]) || isTurn(one.on.words[i])) {
        var rest = one.on.words
        rest[i] = "any"
        alike[rest, default: []].append(at)
      }
      for (_, some) in alike where some.count > 1 && Set(some.map { all[$0].then }).count == 1 { same.formUnion(some) }
    }
    return same
  }
  /// Refuses what opens as something else than what it was when it was saved.
  func comesBack<A>(_ one: Seen<A>, _ what: String) throws {
    guard let again = try open(A.self, one.json).map(Seen.init), again.json == one.json, again.kind == one.kind, again.one == one.one
    else { throw Wrong("\(what) is saved as \(one.json), which opens as something else") }
  }

  /// Everything that has to be so in one state. Gives all that can come of it.
  func right(_ s: Seen<M.State>) throws -> [Answer<M>] {
    let here = said(s.words)
    try comesBack(s, here)
    // It is `now`, and stays so: all that has come by then has to come to an end.
    for (now, _) in M.due(s.one) {
      var been: Set<M.State> = []
      _ = try M.come(s.one, to: now.ms) { at, e in
        guard been.insert(at).inserted else { throw Wrong("\(here): when its time comes it comes again at once, for ever") }
        return try ask(at, e, Now(ms: now.ms, stopped: false)).to
      }
    }
    let still = try stopped(s.one)
    let all = try zip(events, stills).map { try move(s, $0, (still, $1)) }
    let same = forAny(all)
    for (at, one) in all.enumerated() {
      let on = "\(here) on \(said(one.on.words)) -> \(said(one.to.words))"
      for law in laws where M.breaks(law.one, one.move) { throw Wrong("it breaks \(said(law.words)): \(on)") }
      if M.due(one.to.one).count != one.to.words.filter({ $0 == "@due" }).count { throw Wrong("it holds a time that never comes: \(on)") }
      for job in one.jobs { try comesBack(job, "the job \(said(job.words))") }
      if one.movesOn, same.contains(at) { throw Wrong("it goes the same way whichever id it says, so compare it or keep it: \(on)") }
    }
    let silent = Set(all.filter(\.nothing).compactMap { name(of: $0.move.e) }), claimed = Set(M.ignores(s.one).compactMap(name))
    for one in silent.subtracting(claimed).sorted() {
      throw Wrong("\(here) does nothing on \(one), and does not say so: answer it, or put it in `ignores`")
    }
    for one in claimed.subtracting(silent).sorted() { throw Wrong("\(here) says that it ignores \(one), and it always answers that") }
    if !M.ends(s.one), !all.contains(where: \.movesOn) { throw Wrong("nothing leaves \(here): say so in `ends`, or let something") }
    return all
  }

  /// Every state, right or wrong, with as many ids and turns as there is room for.
  func mistaken() throws -> [M.State] {
    for few in stride(from: max(all_.ids, all_.turns.count), through: 2, by: -1) {
      let (ids, turns) = (min(few, all_.ids), min(few, all_.turns.count))
      let with = Tried(ids: ids, turns: (0..<turns).map { all_.turns[$0 * (all_.turns.count - 1) / max(1, turns - 1)] })
      let count = shapes.reduce(0.0) { $0 + pow(Double(ids), Double($1.words.filter(isId).count)) * pow(Double(turns), Double($1.words.filter(isTurn).count)) }
      if count <= 20_000 || few == 2 { return try Picks.all(M.State.self, with, most: 200_000) }
    }
    return []
  }

  let saved = (M.self as? any SavedMachine.Type)?.saved
  if let table = saved?.table, table.isEmpty || !table.utf8.allSatisfy({ (97...122).contains($0) || $0 == 95 }) {
    throw Wrong("a table is named with a to z and _, and not \(table)")
  }
  /// Everything that was ever written has to open.
  func past<A: Finite>(_ type: A.Type, _ was: [String]) throws -> [Seen<A>] {
    try was.map { text in
      guard let one = open(type, text) else {
        throw Wrong("\(text) was saved, and does not open any more: what was released may still be there")
      }
      return try Seen(one)
    }
  }
  /// Refuses what can be written and is not among them.
  func holds<A>(_ past: [Seen<A>], _ all: [Seen<A>], _ can: String) throws {
    let known = Set(past.map(\.kind))
    for one in all where saved != nil && !known.contains(one.kind) {
      throw Wrong("it can \(can) \(one.json), which is not in `saved`: add it there")
    }
  }
  let (rows, owed) = (try past(M.State.self, saved?.states ?? []), try past(M.Job.self, saved?.jobs ?? []))

  var all: [Answer<M>] = []
  let come = try explore([try Seen(M.start)] + rows, key: \.kind) { s in
    let moves = try right(placed(s))
    all += moves
    return moves.map { (said($0.on.words), $0.to) }
  }
  try holds(rows, come, "be saved as")
  try holds(owed, all.flatMap(\.jobs), "owe")
  let real = all.filter { !$0.nothing }
  let heard = Set(real.map(\.on.kind))
  for e in events where !heard.contains(e.kind) { throw Wrong("no state answers \(said(e.words))") }
  let met = Set(come.flatMap(\.met))
  for one in shapes.flatMap(\.met) where !met.contains(one) { throw Wrong("nothing leads to \(one.name)") }
  let owed_ = Set(all.flatMap { $0.jobs.flatMap(\.met) })
  for one in owes.flatMap(\.met) where !owed_.contains(one) { throw Wrong("nothing asks for \(one.name)") }
  // Some single mistake has to break it: another state than the one it goes to, or the jobs of another move.
  let states = try mistaken()
  // As another move has them, or with one forgotten.
  var jobs: [[String]: [M.Job]] = [:]
  for one in all {
    let (words, own) = (one.jobs.map { $0.words.joined(separator: " ") }, one.move.jobs)
    jobs[words] = own
    for gone in own.indices { jobs[Array(words[..<gone] + words[(gone + 1)...])] = Array(own[..<gone] + own[(gone + 1)...]) }
  }
  for law in laws {
    let breaks = states.contains { to in all.contains { M.breaks(law.one, Move(from: $0.move.from, e: $0.move.e, to: to, jobs: $0.move.jobs)) } }
      || all.contains { one in jobs.values.contains { M.breaks(law.one, Move(from: one.move.from, e: one.move.e, to: one.move.to, jobs: $0)) } }
    if !breaks { throw Wrong("nothing could break \(said(law.words)): it says nothing") }
  }
  var lines: [String] = []
  for one in real {
    let line = said(renamed(one.from.words + ["on"] + one.on.words + ["->"] + says(one.to, one.jobs)))
    if !lines.contains(line) { lines.append(line) }
  }
  return Proof(moves: lines.joined(separator: "\n"), kinds: Set(come.map(\.kind)))
}

/// What Swift itself does not refuse: a machine that could learn, by itself, what it was not told. Its file is read where there
/// is one, on the Mac it was written on: so a wrong one never leaves it.
func onlyWhatItIsTold<M: Machine>(_: M.Type, in file: String) throws {
  guard let text = try? String(contentsOfFile: file, encoding: .utf8) else { return }
  // Without what is only said about it: comments and texts.
  let code = text.replacing(/\/\*(?s:.)*?\*\/|\/\/[^\n]*|#"[^\n]*?"#|"(?:[^"\\\n]|\\.)*"/, with: " ")
  let name = "\(M.self)"
  if code.firstMatch(of: try Regex("\\b(enum|struct|extension)\\s+\(name)\\b").wordBoundaryKind(.simple)) == nil {
    throw Wrong("prove it in the file that it is written in, and not in \(file)")
  }
  for one in code.matches(of: /\bimport[ \t]+(?:(?:struct|class|enum|protocol|typealias|func|let|var)[ \t]+)?(\w+)/) where one.1 != "StateMachine" {
    throw Wrong("its file imports \(one.1): it needs nothing but StateMachine, and could look at a clock with that")
  }
  let outside = /\b(random\w*|shuffled?|\w+RandomNumberGenerator|\w+Clock|hashValue|Hasher|CommandLine|readLine|Task|MainActor|unsafe\w*|nonisolated\(unsafe\)|Mirror|ObjectIdentifier|class|actor|Set|Dictionary)\b/
  // Swift's own idea of a word goes on after a dot.
  if let one = code.firstMatch(of: outside.wordBoundaryKind(.simple)) { throw Wrong("it looks at \(one.1), and only what it is told may count") }
}
