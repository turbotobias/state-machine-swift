import SwiftMachine

/// A text written on two devices: the newest is kept.
public enum Draft: Machine {
  public static let proved = prove()
  public enum State: Finite { case empty, saved(last: Turn) }
  public enum Event: Finite { case wrote(turn: Turn), clear }
  public enum Job: Finite { case keep }
  /// What they wrote last would be gone.
  public enum Law: Finite { case theNewestStays }

  public static let start = State.empty
  public static func on(_ s: State, _ e: Event, _ now: Now, _ jobs: inout [Job]) -> State {
    switch e {
    case .wrote(let turn):
      if case .saved(let last) = s, turn <= last { return s }
      jobs.append(.keep)
      return .saved(last: turn)
    case .clear: return .empty
    }
  }
  public static func ignores(_ s: State) -> [Event] { s == .empty ? [.clear] : [.wrote(turn: .any)] }
  public static func breaks(_ law: Law, _ move: Move<Self>) -> Bool {
    if case (.saved(let was), .saved(let last)) = (move.from, move.to) { was > last } else { false }
  }
}
