// A program that sells seats: `shop buy rows.db a 100` or `shop work rows.db`. Kill it whenever you like.
import Examples
import Foundation
import SwiftMachine

let said = Array(CommandLine.arguments.dropFirst())
func word(_ i: Int) -> String { i < said.count ? said[i] : "" }
func say(_ text: String) { FileHandle.standardOutput.write(Data((text + "\n").utf8)) }

switch word(0) {
case "buy":
  let orders = Kept<Order>(in: try Rows(word(1)))
  for i in 0..<(Int(word(3)) ?? 0) {
    let id = "\(word(2))\(i)"
    try orders.create(id)
    try orders.send(id, .hold)
    say("held \(id)")
    try orders.send(id, .pay(ask: Id("ask-\(id)")))
    say("paying \(id)")
  }
case "work":
  // So many ms from now, to see what a later program does.
  let ahead = (Double(word(2)) ?? 0) / 1000
  let orders = Kept<Order>(in: try Rows(word(1), now: { Date() + ahead }))
  try await orders.tick { id, job, key in
    guard case .ask(let ask) = job else { return nil }
    say("asked \(id) \(ask.text) \(key)")
    return .paid(receipt: ask)
  }
default: say("shop buy FILE NAME HOW-MANY, or shop work FILE")
}
