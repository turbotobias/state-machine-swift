# Swift Machine

**Swift’s compiler lets this through.**

<p>
<picture>
  <source media="(prefers-color-scheme: dark)" srcset=".github/invitation-night.webp">
  <img src=".github/invitation-day.webp" width="840" alt="An invitation to dinner at Nora’s. It expired on Friday, and it still says: You’re in!">
</picture>
</p>

## The idea

An invitation has four **states**. Three **events** can happen to it.

<p>
<picture>
  <source media="(prefers-color-scheme: dark)" srcset=".github/moves-night.svg">
  <img src=".github/moves-day.svg" width="640" alt="new becomes sent on send. sent becomes accepted on accept, or expired on late, after 7 days. From expired to accepted there is no way: it is refused.">
</picture>
</p>

Four states times three events is 12 boxes. We try all 12.

| | send | accept | late |
| --- | --- | --- | --- |
| **new** | **sent** | stays | stays |
| **sent** | stays | **accepted** | **expired** |
| **accepted** | stays | stays | stays |
| **expired** | stays | stays | stays |

The bug on the card is in one box: **expired** and **accept**.

Forget a box, and your test fails. Break a rule, and your test fails.

### When to use it

| Use it | Don’t |
| --- | --- |
| A payment, a booking, an invitation | One value that nothing depends on |
| Loading, error and retry together | A plain on and off switch |
| Anything with a timer | A sum or a list |

## Why

Most apps use loose flags: `isLoading`, `error`, `data`, `isRetrying`. Each is on or off. That makes 16 combinations.

<p>
<picture>
  <source media="(prefers-color-scheme: dark)" srcset=".github/flags-night.svg">
  <img src=".github/flags-day.svg" width="640" alt="All 16 combinations of four flags. In 4 of them one flag is on, and they make sense. The other 12 are bugs, such as isLoading and data at once.">
</picture>
</p>

| The bug | What went wrong |
| --- | --- |
| A spinner on top of the result | `isLoading` and `data` are both on |
| A refund for something nobody paid | The refund never asked if it was paid |
| A new try that stops too early | The timer of the old try was still running |

Here there are no loose flags. There is one state at a time.

## Install

**With an agent.** Paste this:

```text
Use https://github.com/turbotobias/swift-machine here. Its README says when and how.
```

**By hand.**

```swift
.package(url: "https://github.com/turbotobias/swift-machine", exact: "0.3.0")
```

| Needs | Runs on |
| --- | --- |
| Swift 6. No other packages, no macros | iOS 17, macOS 14, watchOS 10, tvOS 17, visionOS 1 |

## Write it

This is the invitation on the card. Give it a file of its own. That file may import nothing but `SwiftMachine`.

**1. What can it be?**

```swift
public enum State: Finite { case new, sent(until: Due), accepted, expired }
public static let start = State.new
```

**2. What can happen?**

```swift
public enum Event: Finite { case send, accept, late }
```

**3. What work does it ask for?**

```swift
public enum Job: Finite { case mail, welcome }
```

**4. What happens when?**

```swift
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
```

**5. What comes by itself, and when?**

```swift
public static func due(_ s: State) -> [(Due, Event)] { if case .sent(let until) = s { [(until, .late)] } else { [] } }
```

No timer? Leave it out.

**6. When does nothing happen?**

```swift
public static func ignores(_ s: State) -> [Event] {
  switch s {
  case .new: [.accept, .late]
  case .sent: [.send]
  case .accepted, .expired: [.send, .accept, .late]
  }
}
```

Does it only sometimes do nothing? It goes in the list too.

**7. Where may it end?**

```swift
public static func ends(_ s: State) -> Bool { s == .accepted || s == .expired }
```

It never ends? Leave it out.

**8. What must never happen?**

Each rule says what would break it. It can look at `from`, `e`, `to` and `jobs`.

```swift
public enum Law: Finite { case nobodyGetsInLate, onlyGuestsAreWelcomed }
public static func breaks(_ law: Law, _ move: Move<Self>) -> Bool {
  switch law {
  case .nobodyGetsInLate: move.from == .expired && move.to == .accepted
  case .onlyGuestsAreWelcomed: move.to != .accepted && move.jobs.contains(.welcome)
  }
}
```

<details>
<summary><b>The whole file</b></summary>

```swift
import SwiftMachine

/// An invitation. It runs out after a week. Nobody gets in late.
public enum Invite: SavedMachine {
  public static let proved = prove()
  public enum State: Finite { case new, sent(until: Due), accepted, expired }
  public enum Event: Finite { case send, accept, late }
  public enum Job: Finite { case mail, welcome }
  public enum Law: Finite { case nobodyGetsInLate, onlyGuestsAreWelcomed }

  public static let start = State.new
  /// What happens when? Work goes into `jobs`.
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
  /// What comes by itself, and when?
  public static func due(_ s: State) -> [(Due, Event)] { if case .sent(let until) = s { [(until, .late)] } else { [] } }
  /// When does nothing happen?
  public static func ignores(_ s: State) -> [Event] {
    switch s {
    case .new: [.accept, .late]
    case .sent: [.send]
    case .accepted, .expired: [.send, .accept, .late]
    }
  }
  /// Where may it end?
  public static func ends(_ s: State) -> Bool { s == .accepted || s == .expired }
  /// What must never happen?
  public static func breaks(_ law: Law, _ move: Move<Self>) -> Bool {
    switch law {
    case .nobodyGetsInLate: move.from == .expired && move.to == .accepted
    case .onlyGuestsAreWelcomed: move.to != .accepted && move.jobs.contains(.welcome)
    }
  }
  /// Only if you save it: its table, and one of each state and job you ever saved.
  public static let saved = Saved(
    table: "invites",
    states: [#"{"_tag":"new"}"#, #"{"_tag":"sent","until":0}"#, #"{"_tag":"accepted"}"#, #"{"_tag":"expired"}"#],
    jobs: [#"{"_tag":"mail"}"#, #"{"_tag":"welcome"}"#])
}
```

</details>

## When two answers can come

You send a photo. It is slow, so you send it again. Now two answers can come. Only the last one counts.

Give each try an id. Keep it in the state. Compare it when the answer comes.

```swift
public enum State: Finite { case idle, sending(id: Id), sent }
public enum Event: Finite { case send(id: Id), arrived(id: Id) }
public static func on(_ s: State, _ e: Event, _ now: Now, _ jobs: inout [Job]) -> State {
  switch (s, e) {
  case (.idle, .send(let id)), (.sending, .send(let id)):
    jobs.append(.put(id: id))
    return .sending(id: id)
  // An old answer has another id. Nothing happens.
  case (.sending(let last), .arrived(let id)): return id == last ? .sent : s
  default: return s
  }
}
public static func ignores(_ s: State) -> [Event] {
  s == .sent ? [.send(id: .any), .arrived(id: .any)] : [.arrived(id: .any)]
}
```

The test tries both: the same id, and another one.

A state, an event and a job can hold these:

| It says | Use | Compare | Make one |
| --- | --- | --- | --- |
| Which one | `Id` | `a == b` | `Id("42")` |
| Which came first | `Turn` | `a > b` | `Turn(7)` |
| Until when | `Due` | It goes in `due` | `now + .seconds(60)` |
| One of a few words | An enum of your own, with `Finite` | `a == .lost` | `.lost` |

Make ids and turns outside the machine, and send them in.

## Test it

```swift
@Test func nobodyGetsInLate() throws {
  let file = #filePath.replacing("Tests/AppTests/InviteTests.swift", with: "Sources/App/Invite.swift")
  #expect(try Invite.check(file: file) == """
    new on send -> sent @due + mail
    sent @due on accept -> accepted + welcome
    sent @due on late -> expired
    """)
}
```

`file` is where the machine is written. The test reads it too.

No list yet? Leave it empty. The failed test shows you the list.

Now let a late guest in, as on the card. It compiles. The test says no:

```text
it breaks nobodyGetsInLate: expired on accept -> accepted
```

No test yet? A debug build also checks it, the first time it runs. A release build does not, so your app starts fast.

## Run it

**In a view.** It wakes up by itself when time is up.

```swift
@State private var invite = Live<Invite>()

Button("Accept") { invite.hear(.accept) }
  .disabled(invite.state == .expired)
  .onAppear { invite.work = { job in /* do it. What comes of it is an event: hear it */ } }
```

**One step at a time.** You keep it yourself, in an actor or a loop. It gives you the jobs to do.

```swift
var held = Invite.proved.hold()
let jobs = held.hear(.send)  // [.mail]
held.due                     // when to call `held.wake()`
held.text                    // save this. `try Invite.proved.open(text)` reads it
```

**In a database.** Many copies of your program can share it. Any of them can crash.

Add its table to the machine, and one of each state and job. Later, only add to this list. Never remove.

```swift
public static let saved = Saved(
  table: "invites",
  states: [#"{"_tag":"new"}"#, #"{"_tag":"sent","until":0}"#, #"{"_tag":"accepted"}"#, #"{"_tag":"expired"}"#],
  jobs: [#"{"_tag":"mail"}"#, #"{"_tag":"welcome"}"#])
```

Then:

```swift
let invites = Kept<Invite>(in: try Rows("rows.db"))
try invites.create("ada")
try invites.send("ada", .send)
// Every minute, or at `invites.next`: do what is due.
try await invites.tick { id, job, key in
  switch job {
  case .mail: await mail(id, key)
  case .welcome: await welcome(id, key)
  }
  return nil  // or the event that came of it
}
```

It is saved in SQLite, which every Apple device has.

The state and its jobs are saved together, or not at all. A job's answer and its “done” are saved together too.

A job that fails is tried again after a minute, with the same `key`. No other job has that key. Give it to whoever does the job. Many mail and payment services skip a key they have seen.

## What it can’t do, on purpose

| It can’t | Why not |
| --- | --- |
| **Do a job exactly once** | Nobody can. Your app can crash after the mail is sent, but before that is saved. So the job runs again, with the same `key`. Give the key to the mail service, and it skips the second one |
| **Look outside itself** | The same box must always give the same answer. If it could look at the clock or your variables, testing every box would prove nothing |
| **Take any number or text** | There would be no end of boxes to try. Name the values it can have, or keep it outside and send its id |
| **Be shared by an app and its server** | You update one before the other. Then they no longer agree on the states. Send events instead |
| **Save anywhere but SQLite** | It must survive a crash in the middle. We keep one, and test it hard |

## Good habits

| Do | Not |
| --- | --- |
| An answer from outside is three events: **yes**, **no**, **don’t know** | Treat “don’t know” as “no” |
| Give each question an id, and each answer the same id | Trust the last answer |
| Put a deadline in the state, with `Due` | Start your own timer |
| Ask for work in `jobs` | Do work inside `on` |
| Keep the list of moves in your test. When it changes, read it | Update it without reading |
| Let an app and its server send each other events | Share one machine between them |
| Name what a case holds: `sent(until: Due)` | `sent(Due)`. It is saved without a name |

## More

| Look at | What it is |
| --- | --- |
| [A seat and its payment](Examples/Order.swift) | A bigger example, with a rule for each way to lose money |
| [TypeScript](https://github.com/turbotobias/typescript-machine) · [Rust](https://github.com/turbotobias/rust-machine) · [Blood](https://github.com/turbotobias/blood-machine) | The same, in other languages |
| [AGENTS.md](AGENTS.md) | How to change this repository |
