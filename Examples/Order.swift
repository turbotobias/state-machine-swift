import SwiftMachine

/// A seat, and the money for it.
public enum Order: SavedMachine {
  public static let proved = prove()
  public struct State: Finite {
    public var seat: Seat, charge: Charge
  }
  public enum Seat: Finite { case free, held(until: Due), sold }
  public enum Charge: Finite {
    case unasked
    /// The bank may already have the money, so only the bank ends it.
    case asked(ask: Id, again: Bool)
    case taken(receipt: Id)
  }
  public enum Event: Finite {
    case hold, leave, pay(ask: Id), paid(receipt: Id), refused, late
  }
  public enum Job: Finite { case ask(Id), giveBack(receipt: Id), say(Why) }
  public enum Why: String, Finite { case alreadyTaken, alreadyPaid, onItsWay, noSeat }

  public static let start = State(seat: .free, charge: .unasked)

  public static func on(_ s: State, _ e: Event, _ now: Now, _ jobs: inout [Job]) -> State {
    var to = s
    let hold = Seat.held(until: now + .seconds(15 * 60))
    switch (e, s.seat, s.charge) {
    case (.hold, .sold, _): jobs.append(.say(.alreadyTaken))
    case (.hold, .free, _): to.seat = hold
    case (.hold, .held, _): break

    case (.leave, _, .asked): jobs.append(.say(.onItsWay))
    case (.leave, _, .taken(let receipt)):
      jobs.append(.giveBack(receipt: receipt))
      to = start
    case (.leave, _, .unasked): to = start

    case (.late, .held, .asked): to.seat = hold
    case (.late, .held, _): to.seat = .free
    case (.late, _, _): break

    case (.pay, _, .taken): jobs.append(.say(.alreadyPaid))
    case (.pay(let ask), .held, .asked(let was, let again)):
      if again || was == ask {
        jobs.append(.say(.onItsWay))
      } else {
        jobs.append(.ask(ask))
        to.charge = .asked(ask: ask, again: true)
      }
    case (.pay(let ask), .held, .unasked):
      jobs.append(.ask(ask))
      to.charge = .asked(ask: ask, again: false)
    case (.pay, _, _): jobs.append(.say(.noSeat))

    case (.paid(let receipt), _, .asked): to = State(seat: .sold, charge: .taken(receipt: receipt))
    case (.paid(let receipt), _, .taken(let was)): if was != receipt { jobs.append(.giveBack(receipt: receipt)) }
    case (.paid(let receipt), _, .unasked): jobs.append(.giveBack(receipt: receipt))

    case (.refused, _, .asked): to.charge = .unasked
    case (.refused, _, _): break
    }
    return to
  }

  public static func due(_ s: State) -> [(Due, Event)] { if case .held(let until) = s.seat { [(until, .late)] } else { [] } }

  public static func ignores(_ s: State) -> [Event] {
    switch (s.seat, s.charge) {
    case (.free, _): [.leave, .refused, .late]
    case (.sold, _): [.paid(receipt: .any), .refused, .late]
    case (.held, .unasked): [.hold, .refused]
    case (.held, _): [.hold]
    }
  }

  public enum Law: Finite {
    /// Somebody would sit there for free.
    case soldAndPaid
    /// Two would pay for the same seat.
    case paidAndSold
    /// They would pay for nothing.
    case heldWhileTheBankHasIt
    /// They would think it is on its way.
    case givenBackWithTheMoney
    /// The bank would take it, and nobody would know.
    case noMoneyIsForgotten
  }
  public static func breaks(_ law: Law, _ move: Move<Self>) -> Bool {
    let (from, to) = (move.from, move.to)
    let taken = to.charge.like(.taken(receipt: .any))
    switch law {
    case .soldAndPaid: return to.seat == .sold && !taken
    case .paidAndSold: return taken && to.seat != .sold
    case .heldWhileTheBankHasIt: return from.charge.like(.asked(ask: .any, again: .any)) && to.seat == .free
    case .givenBackWithTheMoney:
      return from.charge.like(.taken(receipt: .any)) && to.charge == .unasked
        && !move.jobs.contains { $0.like(.giveBack(receipt: .any)) }
    case .noMoneyIsForgotten:
      guard case .paid(let receipt) = move.e else { return false }
      return to.charge != .taken(receipt: receipt) && !move.jobs.contains(.giveBack(receipt: receipt))
    }
  }

  public static let saved = Saved(
    table: "orders",
    states: [
      #"{"seat":{"_tag":"free"},"charge":{"_tag":"unasked"}}"#,
      #"{"seat":{"_tag":"held","until":0},"charge":{"_tag":"unasked"}}"#,
      #"{"seat":{"_tag":"held","until":0},"charge":{"_tag":"asked","ask":"a","again":false}}"#,
      #"{"seat":{"_tag":"held","until":0},"charge":{"_tag":"asked","ask":"a","again":true}}"#,
      #"{"seat":{"_tag":"sold"},"charge":{"_tag":"taken","receipt":"a"}}"#,
    ],
    jobs: [
      #"{"_tag":"ask","_0":"a"}"#, #"{"_tag":"giveBack","receipt":"a"}"#, #"{"_tag":"say","_0":"noSeat"}"#,
      #"{"_tag":"say","_0":"onItsWay"}"#, #"{"_tag":"say","_0":"alreadyPaid"}"#, #"{"_tag":"say","_0":"alreadyTaken"}"#,
    ])
}
