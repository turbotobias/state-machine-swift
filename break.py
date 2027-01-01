"""Break one thing at a time in a copy, and see that it is refused, for its own reason. The unbroken ones run first.

    python3 break.py [machines, hands, saving, or words of the ones to run]
"""
import os, queue, re, shutil, signal, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor

NEVER = 'it never ends'
HERE = os.path.dirname(os.path.abspath(__file__))
O, D = 'Order', 'Draft'
LATE = "    case (.late, .held, .asked): to.seat = hold\n"
HOLD = "    let hold = Seat.held(until: now + .seconds(15 * 60))\n"
ASK = "      jobs.append(.ask(ask))\n      to.charge = .asked(ask: ask, again: false)\n"
PAID = "if was != receipt { jobs.append(.giveBack(receipt: receipt)) }"
WROTE = "      if case .saved(let last) = s, turn <= last { return s }\n"
KEEP = "      jobs.append(.keep)\n"
# machine, what is wrong with it, what is changed, and a part of why it is refused.
IN_A_MACHINE = [
(O,'a kind of state not in saved',[('      #"{"seat":{"_tag":"sold"},"charge":{"_tag":"taken","receipt":"a"}}"#,\n','')],'it can be saved as'),
(O,'a kind of job not in saved',[(' #"{"_tag":"giveBack","receipt":"a"}"#,','')],'it can owe'),
(O,'a field renamed','again>twice','does not open any more'),
(O,'a job renamed that may be owed','giveBack>payBack','"receipt":"a"} was saved, and does not open any more'),
(O,'a table with a name for SQL',[('table: "orders"','table: "orders; drop table x"')],'a table is named'),
(O,'hold runs out while the bank has it',[(LATE,LATE.replace('= hold','= .free'))],'it breaks heldWhile'),
(O,'paid, and the seat forgotten',[('to = State(seat: .sold, charge: .taken(receipt: receipt))','to.charge = .taken(receipt: receipt)')],'it breaks paidAndSold'),
(O,'given back without giving',[("      jobs.append(.giveBack(receipt: receipt))\n      to = start",'      to = start')],'it breaks givenBack'),
(O,'a second payment kept, and nobody told',[(PAID,'break')],'it breaks noMoney'),
(O,'a law that catches nothing',[('.asked(ask: .any, again: .any)) && to.seat == .free','.asked(ask: .any, again: .any)) && from.seat == .free')],'it says nothing'),
(O,'a law with no end',[('    case noMoneyIsForgotten\n','    case noMoneyIsForgotten, counts(Int)\n'),('    switch law {\n','    switch law {\n    case .counts: return false\n')],'has no end'),
(O,'a number in an event',[('refused, late\n','refused, late, more(Int)\n'),('    case (.refused, _, _): break','    case (.refused, _, _), (.more, _, _): break')],'Int has no end'),
(O,'a text in an event',[('refused, late\n','refused, late, more(String)\n'),('    case (.refused, _, _): break','    case (.refused, _, _), (.more, _, _): break')],'String has no end'),
(O,'a list in an event',[('refused, late\n','refused, late, more([Id])\n'),('    case (.refused, _, _): break','    case (.refused, _, _), (.more, _, _): break')],'has no end'),
(O,'a number with no end',[('var seat: Seat, charge: Charge','var seat: Seat, charge: Charge, tries = 0')],'Int has no end'),
(O,'it holds itself',[('say(Why) }','say(Why), nest(Nest) }\n  public indirect enum Nest: Finite { case one, more(Nest) }')],'has no end'),
(O,'a number that does not count',[('var seat: Seat, charge: Charge\n','var seat: Seat, charge: Charge, tries = Tries.one\n  }\n  public enum Tries: Int, Finite {\n    case one = 1, two\n')],'counts from 0'),
(O,'a text that is not its name',[('case alreadyTaken,','case alreadyTaken = "taken",')],'says the name of its case'),
(O,'two that look the same',[('say(Why) }','say(Why), extra(Kind?) }\n  public enum Kind: String, Finite { case none }')],'look the same'),
(O,'an event that every state ignores',[('refused, late\n','refused, late, unheard\n'),('    case (.refused, _, _): break','    case (.refused, _, _), (.unheard, _, _): break'),('[.leave, .refused, .late]','[.leave, .refused, .late, .unheard]'),('[.paid(receipt: .any), .refused, .late]','[.paid(receipt: .any), .refused, .late, .unheard]'),('[.hold, .refused]','[.hold, .refused, .unheard]'),('(.held, _): [.hold]','(.held, _): [.hold, .unheard]')],'no state answers'),
(O,'a job that nothing asks for',[('onItsWay, noSeat }','onItsWay, noSeat, never }')],'nothing asks for never'),
(D,'a state that nothing leads to',[('case empty, saved(last: Turn) }','case empty, saved(last: Turn), lost }')],'nothing leads to lost'),
(D,'a state that opens as another',[('saved(last: Turn) }','saved(last: Turn, mark: Bad) }\n  public struct Bad: Finite {\n    var held = false\n    init(_ held: Bool) { self.held = held }\n    public init(from decoder: any Decoder) throws { held = try decoder.singleValueContainer().decode(Bool.self) || true }\n    public func encode(to encoder: any Encoder) throws {\n      var one = encoder.singleValueContainer()\n      try one.encode(held)\n    }\n  }'),('.saved(let last) = s, turn','.saved(let last, _) = s, turn'),('.saved(last: turn)','.saved(last: turn, mark: Bad(false))'),('(.saved(let was), .saved(let last))','(.saved(let was, _), .saved(let last, _))')],'opens as something else'),
(O,'it comes again at once',[(LATE,'    case (.late, .held, .asked): break\n')],'comes again at once'),
(O,'a time that never comes',[('if case .held(let until) = s.seat { [(until, .late)] } else { [] }','[]')],'holds a time that never comes'),
(O,'a job forgotten',[(ASK,ASK.split('\n',1)[1])],'+ held @due unasked on pay #1 -> held @due asked #1'),
(O,'another job than the one it owes',[('jobs.append(.say(.noSeat))','jobs.append(.say(.alreadyPaid))')],'nothing asks for noSeat'),
(D,'a job forgotten the second time',[(KEEP,'      if s == .empty { jobs.append(.keep) }\n')],'+ saved ~1 on wrote ~2 -> saved ~2'),
(D,'an older one wins',[(WROTE,''),(': [.wrote(turn: .any)]',': []')],'it breaks theNewestStays'),
(D,'an event forgotten in one state',[('case .clear: return .empty','case .clear: return s')],'does not say so'),
(D,'an event it says that it ignores, and answers',[('[.clear] :','[.clear, .wrote(turn: .any)] :')],'it always answers that'),
(D,'whichever id it says',[('clear }','clear(by: Id) }'),('? [.clear] :','? [.clear(by: .any)] :')],'whichever id it says'),
# What the machine was not told.
(O,'it reads the clock',[('import SwiftMachine\n','import Foundation\nimport SwiftMachine\n'),(ASK,'      if Date().timeIntervalSince1970 > 0 { return s }\n'+ASK)],'imports Foundation'),
(O,'it reads the clock with a part of a module',[('import SwiftMachine\n','import struct Foundation.Date\nimport SwiftMachine\n'),(ASK,'      if Date().timeIntervalSince1970 > 0 { return s }\n'+ASK)],'imports Foundation'),
(O,'it reads a finer clock',[(ASK,'      if ContinuousClock.now > ContinuousClock.now { return s }\n'+ASK)],'it looks at ContinuousClock'),
(O,'it throws dice',[(ASK,'      if Bool.random() { return s }\n'+ASK)],'it looks at random'),
(O,'it reads a setting',[(ASK,'      if CommandLine.arguments.isEmpty { return s }\n'+ASK)],'it looks at CommandLine'),
(O,'it makes an id of its own',[(ASK,ASK.replace('asked(ask: ask','asked(ask: Id("mine")'))],'it looks at an id of its own'),
(O,'it reads an id',[(ASK,'      if ask.text == "vip" { return s }\n'+ASK)],'it looks at what an id'),
(O,'it reads an id in a text',[(ASK,'      if "\\(ask)" == "vip" { return s }\n'+ASK)],'it looks at what an id'),
(O,'it reads all of itself in a text',[(ASK,'      if String(describing: e).count == 3 { return s }\n'+ASK)],'it looks at what an id'),
(D,'it reads a turn',[(WROTE,'      if turn.number == 3 { return s }\n'+WROTE)],'it looks at what a turn'),
(D,'it makes a turn of its own',[(WROTE,'      if turn > Turn(3) { return s }\n'+WROTE)],'it looks at a turn of its own'),
(O,'it asks whether two times are the same',[(LATE,'    case (.late, .held(let until), _) where until == now + .seconds(15 * 60): to.seat = hold\n'+LATE)],'says something else'),
(O,'it does something else on an even minute',[(LATE,'    case (.late, .held(let until), .unasked) where Due.later(until, now + .seconds(0)) == until: to.seat = hold\n'+LATE)],'says something else'),
(O,'it remembers what it was told, in a box',[('  public static let start','  final class Box: @unchecked Sendable { var told = 0 }\n  static let box = Box()\n  public static let start'),(ASK,'      box.told += 1\n      if box.told % 2 == 1 { return s }\n'+ASK)],'it looks at class'),
(O,'it remembers what it was told, unsafely',[('  public static let start','  nonisolated(unsafe) static var told = 0\n  public static let start'),(ASK,'      told += 1\n      if told % 2 == 1 { return s }\n'+ASK)],'it looks at unsafe'),
]
FIVE = '''import SwiftMachine
/// Five ids at once: wrong only when all five differ.
enum NAME: Machine {
  static let proved = prove()
  enum State: Finite { case none, all(a: Id, b: Id, c: Id, d: Id) }
  enum Event: Finite { case set(a: Id, b: Id, c: Id, d: Id), fifth(e: Id), clear }
  enum Law: Finite { case onlyItsOwnClears }
  static let start = State.none
  static func on(_ s: State, _ e: Event, _ now: Now, _ jobs: inout [Never]) -> State {
    switch (s, e) {
    case (.none, .set(let a, let b, let c, let d)): return .all(a: a, b: b, c: c, d: d)
    case (.all, .clear): return .none
    case (.all(let a, let b, let c, let d), .fifth(let e)):
      let all = [a, b, c, d, e]
      let differ = all.indices.allSatisfy { i in !all[..<i].contains(all[i]) }
      return e == a || differ ? .none : s
    default: return s
    }
  }
  static func ignores(_ s: State) -> [Event] { s == .none ? [.fifth(e: .any), .clear] : [.set(a: .any, b: .any, c: .any, d: .any), .fifth(e: .any)] }
  static func breaks(_: Law, _ move: Move<Self>) -> Bool {
    if case (.all(let a, _, _, _), .fifth(let e)) = (move.from, move.e) { e != a && move.to == .none } else { false }
  }
}
'''
SEVEN = '''import SwiftMachine
/// Seven turns at once: wrong only when two that come are both between two that are there, the one before the other.
enum NAME: Machine {
  static let proved = prove()
  enum State: Finite { case none, all(a: Turn, b: Turn, c: Turn) }
  enum Event: Finite { case set(a: Turn, b: Turn, c: Turn), heard(w: Turn, x: Turn, y: Turn, z: Turn), clear }
  enum Law: Finite { case onlyClearClears }
  static let start = State.none
  static func on(_ s: State, _ e: Event, _ now: Now, _ jobs: inout [Never]) -> State {
    switch (s, e) {
    case (.none, .set(let a, let b, let c)): .all(a: a, b: b, c: c)
    case (.all, .clear): .none
    case (.all(let a, let b, let c), .heard(let w, let x, let y, let z)): a < y && y < x && x < b && z == c && w > c ? .none : s
    default: s
    }
  }
  static func ignores(_ s: State) -> [Event] {
    let heard = Event.heard(w: .any, x: .any, y: .any, z: .any)
    return s == .none ? [heard, .clear] : [.set(a: .any, b: .any, c: .any), heard]
  }
  static func breaks(_: Law, _ move: Move<Self>) -> Bool {
    if case .heard = move.e { move.from != .none && move.to == .none } else { false }
  }
}
'''
TIC = '''import SwiftMachine
/// Two times that wake each other, so that it never gets to what it was told.
enum NAME: Machine {
  static let proved = prove()
  enum State: Finite { case off, tic(until: Due), toc(until: Due) }
  enum Event: Finite { case start, tic, toc, stop }
  static let start = State.off
  static func on(_ s: State, _ e: Event, _ now: Now, _ jobs: inout [Never]) -> State {
    switch (s, e) {
    case (.off, .start): .tic(until: now + .milliseconds(5))
    case (.tic, .stop), (.toc, .stop): .off
    case (.tic(let until), .tic): .toc(until: until)
    case (.toc(let until), .toc): .tic(until: until)
    default: s
    }
  }
  static func due(_ s: State) -> [(Due, Event)] {
    switch s {
    case .off: []
    case .tic(let until): [(until, .tic)]
    case .toc(let until): [(until, .toc)]
    }
  }
  static func ignores(_ s: State) -> [Event] {
    switch s {
    case .off: [.tic, .toc, .stop]
    case .tic: [.toc, .start]
    case .toc: [.tic, .start]
    }
  }
}
'''
WHOLE = [('five ids at once', FIVE, 'it breaks onlyItsOwnClears'), ('two turns between two', SEVEN, 'it breaks onlyClearClears'), ('two times that wake each other', TIC, 'comes again at once')]
# These the compiler refuses.
HAND = 'import Examples\nimport SwiftMachine\n@MainActor func hand() {\n  var seat = Order.proved.hold()\n  let live = Live<Order>()\n  _ = live\n  seat.hear(.hold)\n'
BY_HAND = [
('proved by hand', 'let p = Proved<Order>(kinds: nil)', "initializer is inaccessible"),
('a state put in', 'seat.state = Order.start', "setter is inaccessible"),
('a state put in on a screen', 'live.state = Order.start', "setter is inaccessible"),
('a state changed', 'seat.state.seat = .free', "setter is inaccessible"),
('a machine that is not saved', 'let p = Kept<Draft>(in: try! Rows(":memory:"))', "'Draft' does not conform to protocol 'SavedMachine'"),
('an event that is none', 'seat.hear(.steal)', "has no member 'steal'"),
('an id from a text', 'seat.hear(.pay(ask: "ask 1"))', "expected argument type 'Id'"),
('which id is less', 'print(Id("a") < Id("b"))', "'Id' conform to 'Comparable'"),
('an event forgotten', 'let e = Order.Event.hold\n  switch e { case .hold, .leave: break }', 'switch must be exhaustive'),
('a move made by hand', 'let p = Move<Order>(from: Order.start, e: .hold, to: Order.start, jobs: [])', 'inaccessible'),
('it changes what it was given', 'func on(_ s: Order.State) { s.seat = .free }', "'s' is a 'let' constant"),
('it remembers what it was told', 'enum Told { static var told = 0 }', 'not concurrency-safe'),
]
P, Q = 'Sources/SwiftMachine/Proved.swift', 'Sources/SwiftMachine/Rows.swift'
SAVE = "      if try save(id, revision, to, jobs, did) { return to }\n"
WORK = "        if let e = try await work(id, job, key) { _ = try turn(id, e, did: owed[0]) } else { "
DONE = '_ = try run("delete from \\(t)_jobs where n = ?1", owed[0]) '
ANSWER = "_ = try turn(id, e, did: owed[0]) }"
IN_SAVING = [
('the revision is not looked at',Q,"where id = ?1 and revision = ?4 returning id","where id = ?1 and ?4 >= 0 returning id",'twoTellItSomething'),
('somebody else was first, and nobody notices',Q,SAVE,"      _ = try save(id, revision, to, jobs, did)\n      return to\n",'twoTellItSomething'),
('somebody else was first, and it gives up',Q,"let tries = 20","let tries = 1",'twoTellItSomething'),
('the jobs are not kept with the row',Q,"let owed = try jobs.map","let owed = try jobs.dropFirst().map",'oneTellsItSomething'),
('the jobs of a row that was not saved',Q,"select ?1, ?2 where changes() > 0","select ?1, ?2",'twoTellItTheSame'),
('done before it is done',Q,WORK,"        "+DONE+"\n"+WORK,'oneTellsItSomething'),
('a job is never marked done',Q,DONE,'','aJobWithNoAnswer'),
('its answer is saved, and the job is still owed',Q,ANSWER,"_ = try turn(id, e) }",'oneTellsItSomething'),
('its answer is saved, and then that it is done',Q,ANSWER,"_ = try turn(id, e); "+DONE+"}",'oneTellsItSomething'),
('done, and its answer was not saved',Q,"where n = ?1 and changes() > 0","where n = ?1",'oneDoesAJobWhileAnother'),
('an answer that changes nothing, and the job is still owed',Q,"jobs.isEmpty, did == nil {","jobs.isEmpty {",'aJobWithNoAnswer'),
('another key each time',Q,"set at = ?2 where","set at = ?2, key = lower(hex(randomblob(16))) where",'aJobIsTriedAgain'),
('a key that another job has',Q,"default (lower(hex(randomblob(16))))","default 'a key'",'aJobIsTriedAgain'),
('a key that is the same in every database',Q,"returning n, key, id, job","returning n, cast(n as text) as key, id, job",'aJobIsTriedAgain'),
('the deadline is not saved',Q,"let due = M.first(to).map { Value.number($0.0.ms) } ?? .none","let due = Value.none",'oneTellsItToWait'),
('a deadline put off for too long',Q,".number(come), .number(come + minute)",".number(come), .number(come + 60 * minute)",'oneTellsItToWait'),
('SQL: a deadline a moment late',Q,"where due <= ?1","where due < ?1",'aHoldRunsOut'),
('SQL: not the oldest job',Q,"order by at, n limit 1","order by at, n desc limit 1",'twoDoNotDoTheSame'),
('SQL: a job is not put off',Q,"set at = ?2 where","set at = ?2 - ?2 where",'twoDoNotDoTheSame'),
('SQLite: half of it is kept',Q,'ask(Ask(sql: "rollback"','ask(Ask(sql: "commit"','halfOfItIsNeverKept'),
('SQLite: said before it is on the disk',Q,"pragma synchronous = full","pragma synchronous = normal",'whatIsSaidIsOnTheDisk'),
('a bad row stops the others',Q,'catch let why as Down { throw why } catch { left.append((id, "its','catch let why as Unknown { throw why } catch { left.append((id, "its','oneThatCannotBeOpened'),
('a bad job stops the others',Q,'catch let why as Down { throw why } catch { left.append((id, text','catch let why as Unknown { throw why } catch { left.append((id, text','oneThatCannotBeOpened'),
('a state that was never proved is opened',P,"text), knows(state) else","text) else",'oneThatCannotBeOpened'),
('a second one replaces the first',Q,"on conflict do nothing returning id","on conflict do update set row = ?2 returning id",'itIsSaved'),
('what was not proved happens',P,'      guard knows(to) else { throw Unknown(text: "\\(to)") }\n','','whatWasNotProved'),
('what has come is told after what happens',P,"    while let (time, late) = M.first(s), time.ms <= now.ms { s = try tell(s, late) }\n    if let e { s = try tell(s, e) }\n","    if let e { s = try tell(s, e) }\n    while let (time, late) = M.first(s), time.ms <= now.ms { s = try tell(s, late) }\n",'whereItIsHeld'),
('a job that names another is no mistake','Sources/SwiftMachine/Prove.swift',"for other in another(held[i]) {","for other in another(held[i]).prefix(0) {",'aLawMaySayWhich'),
('a move sees the jobs of the one before',P,"var own: [M.Job] = []","var own = jobs\n      jobs = []",'aMoveSeesOnly'),
('a screen does not wake',P,"        self.wake()\n","",'oneThatAScreenShows'),
('it stops itself as it wakes',P,"        self.alarm = nil\n","",'whatItDoesWhenItWakes'),
('a time loses a millisecond','Sources/SwiftMachine/Machine.swift',"* 1000).rounded())","* 1000).rounded(.down))",'aTimeIsTheSame'),
('what was put off is waited for',P,"        guard !Task.isCancelled else { return }\n","",'whatIsPutOff'),
('what has come is waited for',P,"        if left > 0 { do {","        if left >= 0 { do {",'whatHasComeIsNotWaitedFor'),
('a clock that is set back puts it off',P,"        self.latest = max(self.latest, due)\n","",'aClockThatIsSetBack'),
('a job inside a job comes first',P,"    guard !working else { return }\n","",'jobsAreDone'),
]


def sh(cmd, cwd, most=300):
    """One that never ends is stopped, with all that it started."""
    p = subprocess.Popen(cmd, cwd=cwd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, stdin=subprocess.DEVNULL, start_new_session=True)
    try: said, _ = p.communicate(timeout=most)
    except subprocess.TimeoutExpired:
        os.killpg(p.pid, signal.SIGKILL)
        # Swift runs the tests in a program that is of no group of ours: it is known by the folder it runs from.
        subprocess.run(['pkill', '-9', '-f', os.path.realpath(cwd) + '/'])
        said, _ = p.communicate()
        return 1, said + NEVER
    return p.returncode, re.sub(r'\x1b\[[0-9;]*m', '', said)
def copy(d): shutil.copytree(HERE, d, ignore=shutil.ignore_patterns('.build', '.git', '*.sh'))


def machines(todo, d):
    """All of them in one program, each under a name of its own, which tells what was said about each."""
    copy(d)
    os.makedirs(d + '/Faults')
    p = open(d + '/Package.swift').read()
    open(d + '/Package.swift', 'w').write(p.replace('  targets: [\n', '  targets: [\n    .executableTarget(name: "Faults", dependencies: ["SwiftMachine", "Examples"], path: "Faults"),\n'))
    calls = []
    for i, (machine, _, change, _) in enumerate(todo):
        name = f'Fault{i}'
        if len(todo[i]) == 4 and machine in (O, D):
            t = open(f'{HERE}/Examples/{machine}.swift').read()
            if isinstance(change, str):
                j = t.index('  public static let saved'); t = t[:j].replace(*change.split('>')) + t[j:]
            else:
                for a, z in change:
                    assert t.count(a) == 1, (todo[i][1], a, t.count(a)); t = t.replace(a, z)
            t = re.sub(rf'\benum {machine}\b', f'enum {name}', t); right = f'try! {machine}.check(file: "")'
        else: t, right = change.replace('NAME', name), '""'
        f = f'{d}/Faults/{name}.swift'; open(f, 'w').write(t)
        calls.append(f'tell({i}, {name}.self, "{f}", {right})')
    open(d + '/Faults/main.swift', 'w').write('''import Examples
import SwiftMachine
func tell<M: Machine>(_ i: Int, _: M.Type, _ file: String, _ right: String) {
  do {
    let moves = try M.check(file: file).split(separator: "\\n"), was = right.split(separator: "\\n")
    print("\\(i)\\t" + (moves.filter { !was.contains($0) }.map { "+ \\($0)" } + was.filter { !moves.contains($0) }.map { "- \\($0)" }).joined(separator: " | "))
  } catch { print("\\(i)\\t\\(error)") }
}
''' + '\n'.join(calls) + '\n')
    rc, said = sh(['swift', 'run', 'Faults'], d)
    if rc: sys.exit('the faults do not build: ' + '\n'.join(l for l in said.split('\n') if 'error:' in l)[:3000] + said[-500:])
    told = dict(l.split('\t', 1) for l in said.split('\n') if re.match(r'\d+\t', l))
    return [(name, True, told.get(str(i), ''), why) for i, (_, name, _, why) in enumerate(todo)]


words = sys.argv[1:]
def some(all, at, kind): return [t for t in all if not words or kind in words or any(w in t[at] for w in words)]
with tempfile.TemporaryDirectory() as TMP:
    TMP = os.path.realpath(TMP)
    free = queue.Queue()
    def worker(i):
        d = f'{TMP}/worker{i}'; copy(d)
        rc, said = sh(['swift', 'test'], d) if i == 0 else sh(['swift', 'build', '--build-tests'], d)
        if rc: sys.exit('unbroken fails: ' + said[-3000:])
        free.put(d); return d
    def by_hand(t):
        name, text, why = t; f = f'{TMP}/{re.sub("[^a-z]+", "-", name.lower())}.swift'
        open(f, 'w').write(HAND + ('  ' + text if text else '') + '\n}\n')
        rc, said = sh(['swiftc', '-swift-version', '6', '-typecheck', '-I', BUILT, f], TMP)
        return name, rc, said, why
    def saving(t):
        name, f, a, z, test = t; d = free.get(); p = f'{d}/{f}'; whole = open(p).read()
        try:
            assert whole.count(a) == 1, (name, a, whole.count(a))
            open(p, 'w').write(whole.replace(a, z))
            rc, said = sh(['swift', 'build', '--build-tests'], d)
            if rc: return name, 0, 'it was not tested: ' + '\n'.join(l for l in said.split('\n') if 'error:' in l)[:1500], 'recorded'
            rc, said = sh(['swift', 'test', '--skip-build', '--filter', test], d, 20)
            if 'No matching test' in said or 'with 0 tests' in said: rc, said = 0, 'it was not tested: ' + said[-1500:]
            return name, rc, said, next((why for why in ('recorded an issue', NEVER) if why in said), 'unexpected signal')
        finally: open(p, 'w').write(whole); free.put(d)
    with ThreadPoolExecutor(5) as ex:
        faults = some([*IN_A_MACHINE, *((None, n, t, w) for n, t, w in WHOLE)], 1, 'machines')
        judged = ex.submit(machines, faults, TMP + '/machines') if faults else None
        saves = some(IN_SAVING, 0, 'saving')
        places = [ex.submit(worker, i) for i in range(4 if saves else 1)]
        BUILT = places[0].result() + '/.build/out/Products/Debug'
        name, rc, said, _ = by_hand(('unbroken', '', ''))
        if rc: sys.exit(f'{name} by hand fails: {said[-3000:]}')
        print('unbroken passes', flush=True)
        hands = [ex.submit(by_hand, t) for t in some(BY_HAND, 0, 'hands')]
        kept = [ex.submit(saving, t) for t in saves]
        missed = count = 0
        for name, rc, said, why in (*(judged.result() if judged else []), *(r.result() for r in [*hands, *kept])):
            right = rc and why in said; count += 1; missed += not right
            line = next((l.strip() for l in said.split('\n') if why in l), said[-1500:])
            print(('caught      ' if right else 'NOT CAUGHT  ') + name + ('\n            ' + line[:300]), flush=True)
print(f'{count - missed} of {count} caught')
sys.exit(missed > 0)
