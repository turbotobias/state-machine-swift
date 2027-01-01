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
    let tree = try SwiftMachine.apart(one)
    var met: [Case] = []
    (self.one, words, json) = (one, SwiftMachine.words(tree) { met.append($0) }, SwiftMachine.json(tree))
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
  return try together(A.self, each(try SwiftMachine.apart(one)))
}
/// The same, when every time is this one.
private func timed<A: Finite>(_ one: A, _ ms: Int64) throws -> A {
  try with(one) { if case .due = $0 { .due(ms) } else { $0 } }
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

/// One of every kind, then a second of every kind, and so on: those of a kind far from each other.
private func byTurns<A>(_ all: [A], _ kind: (A) -> [String]) -> [A] {
  var rows: [[A]] = [], known: [[String]: Int] = [:]
  for one in all {
    let kind = kind(one), at = known[kind] ?? rows.count
    known[kind] = at
    if at == rows.count { rows.append([one]) } else { rows[at].append(one) }
  }
  return (0..<(rows.map(\.count).max() ?? 0)).flatMap { i in
    rows.compactMap { row in i < row.count ? row[i % 2 == 0 ? i / 2 : (row.count + 1) / 2 + i / 2] : nil }
  }
}
/// Whether it holds for some pair: the first of both are asked first.
private func somePair<A, B>(_ all: [A], _ others: [B], _ holds: (A, B) -> Bool) -> Bool {
  for n in 0..<max(all.count, others.count) {
    if n < others.count, all.prefix(n + 1).contains(where: { holds($0, others[n]) }) { return true }
    if n < all.count, others.prefix(n).contains(where: { holds(all[n], $0) }) { return true }
  }
  return false
}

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
  // are, and turns with room between them; and an event is tried once for each place that what it holds can have beside
  // those: the same as one of them, or between. That is every way there is.
  let (ids, turns) = ((most(shapes, isId), most(happens, isId)), (most(shapes, isTurn), most(happens, isTurn)))
  let letters = (0...(ids.0 + ids.1)).map(letter), room = Int64(1) << (turns.1 + 1), top = Int64(turns.0 + 1) * room
  func places(_ line: [Int64]) -> [Int64] {
    let ends = [0] + line + [top]
    return line + zip(ends, ends.dropFirst()).map { ($0 + $1) / 2 }
  }
  func placed(_ s: Seen<M.State>) throws -> Seen<M.State> {
    var been: [String] = []
    let order = Set(s.words.filter(isTurn)).compactMap { Int64($0.dropFirst()) }.sorted()
    return try Seen(with(s.one) { held in
      switch held {
      case .id(let id):
        if !been.contains(id) { been.append(id) }
        return .id(letter(been.firstIndex(of: id) ?? 0))
      case .turn(let turn): return .turn(Int64((order.firstIndex(of: turn) ?? 0) + 1) * room)
      default: return held
      }
    })
  }
  /// What a word could be instead, beside these: one that is there, or another.
  func could(_ word: String, beside words: [String]) -> [String] {
    var had: [String] = []
    for one in words where one.first == word.first && !had.contains(one) { had.append(one) }
    if isId(word) { return had + letters.map { "#\($0)" }.filter { !had.contains($0) }.prefix(1) }
    return places(had.compactMap { Int64($0.dropFirst()) }.sorted()).map { "~\($0)" }
  }
  func holds(_ word: String) -> Bool { isId(word) || isTurn(word) }
  /// The same, holding these.
  func holding<A: Finite>(_ one: A, _ held: [String]) throws -> A {
    var i = -1
    return try with(one) {
      switch $0 {
      case .id:
        i += 1
        return .id(String(held[i].dropFirst()))
      case .turn:
        i += 1
        return .turn(Int64(held[i].dropFirst()) ?? 0)
      default: return $0
      }
    }
  }
  /// An event, and the same with other times in it.
  typealias Happens = (e: Seen<M.Event>, later: M.Event)
  var known: [[String]: [Happens]] = [:]
  /// Every event there is, for a state that holds these.
  func events(for words: [String]) throws -> [Happens] {
    let here = Set(words.filter(holds)).sorted()
    if let all = known[here] { return all }
    let all = try happens.flatMap { e in
      var some: [[String]] = [[]]
      for word in e.words.filter(holds) {
        some = some.flatMap { held in could(word, beside: here + held).map { held + [$0] } }
        if some.count > 20_000 { throw Wrong("\(M.Event.self) can be more than 20000 things: a number, or too much at once") }
      }
      return try some.map { held in
        let one = try holding(e.one, held)
        return (try Seen(one), try timed(one, 1))
      }
    }
    known[here] = all
    return all
  }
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
  /// Asked again a minute later with other times in the event, and when all times are one: it has to say the same.
  func move(_ from: Seen<M.State>, _ it: Happens, _ still: M.State) throws -> Answer<M> {
    let e = it.e
    let one = try ask(from.one, e.one, Now(ms: 0, stopped: false))
    let again = try ask(from.one, it.later, Now(ms: 60_000, stopped: false))
    let third = try ask(still, e.one, Now(ms: 0, stopped: true))
    func says(_ it: (to: M.State, jobs: [M.Job])) throws -> [String] { try SwiftMachine.says(seen(it.to), seen(it.jobs)) }
    let then = try says(one)
    guard try then == says(again), try then == says(third) else {
      throw Wrong("on \(said(e.words)) \(said(from.words)) says something else when it is asked again")
    }
    return Answer(
      move: Move(from: from.one, e: e.one, to: one.to, jobs: one.jobs), from: from, on: e, to: try seen(one.to), jobs: try seen(one.jobs),
      nothing: again.jobs.isEmpty && again.to == from.one, then: then.joined(separator: "\n"))
  }
  /// Whether an id or a turn in the event makes no difference: with any other in its place it goes the same way.
  func forAny(_ one: Answer<M>) throws -> Bool {
    let held = one.on.words.filter(holds)
    return try held.indices.contains { i in
      try could(held[i], beside: one.from.words + held).allSatisfy { other in
        var instead = held
        instead[i] = other
        let it = try ask(one.from.one, try holding(one.on.one, instead), Now(ms: 0, stopped: false))
        return try says(seen(it.to), seen(it.jobs)).joined(separator: "\n") == one.then
      }
    }
  }
  var back: Set<String> = []
  /// Refuses what opens as something else than what it was when it was saved.
  func comesBack<A>(_ one: Seen<A>, _ what: String) throws {
    guard back.insert("\(A.self) \(one.json)").inserted else { return }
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
    let still = try timed(s.one, 0)
    let all = try events(for: s.words).map { try move(s, $0, still) }
    for one in all {
      let on = "\(here) on \(said(one.on.words)) -> \(said(one.to.words))"
      for law in laws where M.breaks(law.one, one.move) { throw Wrong("it breaks \(said(law.words)): \(on)") }
      if M.due(one.to.one).count != one.to.words.filter({ $0 == "@due" }).count { throw Wrong("it holds a time that never comes: \(on)") }
      for job in one.jobs { try comesBack(job, "the job \(said(job.words))") }
      if one.movesOn, try forAny(one) { throw Wrong("it goes the same way whichever id it says, so compare it or keep it: \(on)") }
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
    // The places of those that are there, then the first between them, and the first beside those.
    var line: [Int64] = []
    for step in [room, room / 2, room / 4] where step > 0 {
      for turn in stride(from: step, to: top, by: Int64.Stride(step)) where !line.contains(turn) { line.append(turn) }
    }
    for few in stride(from: max(2, letters.count, line.count), through: 2, by: -1) {
      let with = Tried(ids: min(few, letters.count), turns: Array(line.prefix(few)))
      let count = shapes.reduce(0.0) {
        $0 + pow(Double(with.ids), Double($1.words.filter(isId).count)) * pow(Double(with.turns.count), Double($1.words.filter(isTurn).count))
      }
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
  for (e, _) in try events(for: []) where !heard.contains(e.kind) { throw Wrong("no state answers \(said(e.words))") }
  let met = Set(come.flatMap(\.met))
  for one in shapes.flatMap(\.met) where !met.contains(one) { throw Wrong("nothing leads to \(one.name)") }
  let owed_ = Set(all.flatMap { $0.jobs.flatMap(\.met) })
  for one in owes.flatMap(\.met) where !owed_.contains(one) { throw Wrong("nothing asks for \(one.name)") }
  // Some single mistake has to break it: another state than the one it goes to, the jobs of another move, one forgotten, or
  // one that names another.
  let states = try mistaken()
  func another(_ word: String) -> [String] {
    if isId(word) { return Array(letters.map { "#\($0)" }.filter { $0 != word }.prefix(1)) }
    return [room / 2, room, top - room / 2].map { "~\($0)" }
  }
  var jobs: [[String]: [M.Job]] = [:]
  for one in all {
    let (words, own) = (one.jobs.map { $0.words.joined(separator: " ") }, one.move.jobs)
    jobs[words] = own
    for at in own.indices {
      jobs[Array(words[..<at] + words[(at + 1)...])] = Array(own[..<at] + own[(at + 1)...])
      let held = one.jobs[at].words.filter(holds)
      for i in held.indices {
        for other in another(held[i]) {
          var (names, says, all) = (held, words, own)
          names[i] = other
          all[at] = try holding(own[at], names)
          says[at] = try seen([all[at]]).flatMap(\.words).joined(separator: " ")
          jobs[says] = all
        }
      }
    }
  }
  func caseOf(_ words: [String]) -> [String] { words.filter { !holds($0) } }
  let ways = byTurns(all) { caseOf($0.from.words + ["on"] + $0.on.words) }
  let others = byTurns(try states.map(seen)) { caseOf($0.words) }
  for law in laws {
    // The few lists of jobs first: what only they can break is not tried with every state there could be.
    let breaks = somePair(Array(jobs.values), ways) { M.breaks(law.one, Move(from: $1.move.from, e: $1.move.e, to: $1.move.to, jobs: $0)) }
      || somePair(others, ways) { M.breaks(law.one, Move(from: $1.move.from, e: $1.move.e, to: $0.one, jobs: $1.move.jobs)) }
    if !breaks { throw Wrong("nothing could break \(said(law.words)): it says nothing") }
  }
  var lines: [String] = [], said_: Set<String> = []
  for one in real {
    let line = said(renamed(one.from.words + ["on"] + one.on.words + ["->"] + says(one.to, one.jobs)))
    if said_.insert(line).inserted { lines.append(line) }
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
  for one in code.matches(of: /\bimport[ \t]+(?:(?:struct|class|enum|protocol|typealias|func|let|var)[ \t]+)?(\w+)/) where one.1 != "SwiftMachine" {
    throw Wrong("its file imports \(one.1): it needs nothing but SwiftMachine, and could look at a clock with that")
  }
  let outside = /\b(random\w*|shuffled?|\w+RandomNumberGenerator|\w+Clock|hashValue|Hasher|CommandLine|readLine|Task|MainActor|unsafe\w*|nonisolated\(unsafe\)|Mirror|ObjectIdentifier|class|actor|Set|Dictionary)\b/
  // Swift's own idea of a word goes on after a dot.
  if let one = code.firstMatch(of: outside.wordBoundaryKind(.simple)) { throw Wrong("it looks at \(one.1), and only what it is told may count") }
}
