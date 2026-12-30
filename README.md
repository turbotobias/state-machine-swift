# State machine for Swift

**Your compiler lets this through, but our state machine doesn’t.**

<picture>
  <source media="(prefers-color-scheme: dark)" srcset=".github/invitation-night.webp">
  <img src=".github/invitation-day.webp" width="840" alt="An invitation to dinner at Nora’s. It expired on Friday, and it still says: You’re in!">
</picture>

**No unintended state.** You write what something can be and what can happen to it, as Swift enums. Every event is tried in
every state before it may run.

An app keeps `isLoading`, `error`, `data` and `isRetrying` apart, and sixteen combinations exist where four mean something.
The other twelve are the bugs: the spinner over the result, the refund for what was never paid, the timer of the last attempt
that ends this one. Here they are one state, and every event was tried in every state it can come to. If one is not answered,
or a law breaks, it is refused, with the shortest way there.

## Start

It needs Swift 6, and iOS 17, macOS 14, watchOS 10, tvOS 17 or visionOS 1. It has no dependencies and no macros.

```swift
.package(url: "https://github.com/turbotobias/state-machine-swift", exact: "0.1.8")
```

This is the invitation on the card. A machine is its types and a few functions:

```swift
import StateMachine

/// An invitation: it runs out after a week, and nobody gets in late.
public enum Invite: SavedMachine {
  public static let proved = prove()
  public enum State: Finite { case new, sent(until: Due), accepted, expired }
  public enum Event: Finite { case send, accept, late }
  public enum Job: Finite { case mail, welcome }
  public enum Law: Finite { case nobodyGetsInLate, onlyGuestsAreWelcomed }

  public static let start = State.new
  /// What it is after `e`. What is to be done about it goes into `jobs`.
  public static func on(_ s: State, _ e: Event, _ now: Now, _ jobs: inout [Job]) -> State {
    switch (s, e) {
    case (.new, .send):
      jobs.append(.mail)
      return .sent(until: now + .seconds(7 * 86_400))
    case (.sent, .accept):
      jobs.append(.welcome)
      return .accepted
    case (.sent, .late): return .expired
    default: return s
    }
  }
  /// The times it waits for, and the event that comes at each.
  public static func due(_ s: State) -> [(Due, Event)] { if case .sent(let until) = s { [(until, .late)] } else { [] } }
  /// Every state says which events do nothing there. One too many or too few is refused.
  public static func ignores(_ s: State) -> [Event] {
    switch s {
    case .new: [.accept, .late]
    case .sent: [.send]
    case .accepted, .expired: [.send, .accept, .late]
    }
  }
  /// Where it may stay for good.
  public static func ends(_ s: State) -> Bool { s == .accepted || s == .expired }
  /// The laws, each by what would break it.
  public static func breaks(_ law: Law, _ move: Move<Self>) -> Bool {
    switch law {
    case .nobodyGetsInLate: move.from == .expired && move.to == .accepted
    case .onlyGuestsAreWelcomed: move.to != .accepted && move.jobs.contains(.welcome)
    }
  }
  /// Only for one that is saved: its table, and one of every kind of state and job ever written there.
  public static let saved = Saved(
    table: "invites",
    states: [#"{"_tag":"new"}"#, #"{"_tag":"sent","until":0}"#, #"{"_tag":"accepted"}"#, #"{"_tag":"expired"}"#],
    jobs: [#"{"_tag":"mail"}"#, #"{"_tag":"welcome"}"#])
}
```

A test proves it, and holds every move there is:

```swift
@Test func nobodyGetsInLate() throws {
  #expect(try Invite.check() == """
    new on send -> sent @due + mail
    sent @due on accept -> accepted + welcome
    sent @due on late -> expired
    """)
}
```

Let an expired one in, as on the card. It compiles, and it is refused:

```text
it breaks nobodyGetsInLate: expired on accept -> accepted
```

It is also proved by itself, in a debug build, the first time it is used: a wrong one stops there with the reason. A released
app does not prove it again, so it starts at once.

## Run it

In a view. It is observable, wakes by itself when its time comes, and hands out its jobs one after the other:

```swift
@State private var invite = Live<Invite>()

Button("Accept") { invite.hear(.accept) }
  .disabled(invite.state == .expired)
  .onAppear { invite.work = { job in /* do it, or start it; what comes of it is an event: hear it */ } }
```

What does its jobs without the machine itself goes in at once: `Live<Invite> { job in mail.send(job) }`. An app with a
`Live` of its own writes `StateMachine.Live`.

In an actor, behind a lock or in a loop of your own, as a value:

```swift
var held = Invite.proved.hold()
let jobs = held.hear(.send)  // [.mail]
held.due                     // when to call `held.wake()`
held.text                    // to keep it, and `try Invite.proved.open(text)` to go on
```

Saved in the system's SQLite, where any number of programs share it and any of them may die at any moment:

```swift
let invites = Kept<Invite>(in: try Rows("rows.db"))
try invites.create("ada")
try invites.send("ada", .send)
// At `invites.next`, or whenever the program wakes: every deadline that has come, and every job that is owed.
try await invites.tick { id, job in
  switch job {
  case .mail: await mail(id)
  case .welcome: await welcome(id)
  }
  return nil  // or the event that came of it
}
```

A row and the jobs it owes are saved together or not at all. When a job fails it comes again in a minute.

## What is refused

| | |
| --- | --- |
| An event that a state forgot | It has to be answered, or named in `ignores` |
| A law that some move breaks | Shown with the move; a law that nothing could break is refused too |
| A state that nothing leaves, or that nothing leads to | Unless it says that it `ends` there |
| A job that nothing asks for | |
| A deadline that never comes, or that comes again for ever | |
| An id in an event that nobody compares | A late answer to an old question would pass for the new one |
| A number, a text or a list without end | Name what it can be: a count is `enum Tries: Int, Finite { case none, one, two }` |
| A machine that looks at the clock, chance or what an id holds | The same state and event always give the same |
| A saved row or job that a new version can not open | What `saved` lists has to open for ever: only add to it |

**What it can not do:** a job is done at least once, so twice after a crash at the wrong moment. Give its id to whoever does
it. A machine that no test proves is not caught before a debug build runs it. One that calls a function of yours that looks
at the clock may not be caught either: keep all of it in its own file, which imports nothing but `StateMachine`.

## When, and how

- **Use it** when two or more values limit each other: flags, a status and a timestamp, a request that is out, a timer, a
  count of tries. One value that nothing depends on stays a plain variable.
- Write down the combinations that mean something. Those are the states, and each holds only what it has. The ones that must
  not be are the laws.
- An answer from outside is three events: yes, no, and nobody knows. It carries the `Id` or `Turn` of what was asked.
- A deadline is a field with `Due` and an entry in `due`, never a timer of your own.
- `on` does nothing itself: it puts jobs in `jobs`.
- Name what it holds, or the label is `_0` in what is saved.
- Keep the list of moves in a test. When it changes, read it: that is what your change does.
- One machine lives in one program. Between programs, send events and show what comes out, never the state.

## More

- [Examples/Order.swift](Examples/Order.swift): a seat, its hold and its payment, with a law for each way to lose money.
- The same for [TypeScript and Effect](https://github.com/turbotobias/state-machine-ts-effect),
  [Rust](https://github.com/turbotobias/state-machine-rust) and
  [Blood](https://github.com/turbotobias/state-machine-blood), with the same tables. The names of cases are written as each
  language does.
- [AGENTS.md](AGENTS.md): how to change this repository.
