import SwiftMachine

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
