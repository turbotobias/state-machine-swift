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
