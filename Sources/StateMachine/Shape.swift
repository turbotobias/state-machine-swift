/// What a type can hold, read from what Swift writes for `Codable`: every value of it, and each value in words and as JSON.
import Foundation

/// One value, taken apart.
indirect enum Tree: Hashable {
  case id(String), turn(Int64), due(Int64), yes(Bool), none
  /// One of an enum of texts or numbers.
  case word(String, of: ObjectIdentifier)
  case number(Int64, of: ObjectIdentifier)
  /// An enum that holds something has a tag, and a struct has none.
  case all(tag: String?, of: ObjectIdentifier, [Field])
}
struct Field: Hashable { let name: String; var held: Tree }

/// The ids and the turns that a value is tried with.
struct Tried {
  let ids: Int, turns: [Int64]
  static let one = Tried(ids: 1, turns: [1])
}
/// `a`, `b` and so on.
func letter(_ i: Int) -> String { i < 26 ? String(UnicodeScalar(UInt8(97 + i))) : "a\(i)" }

/// The names of the cases of an enum, from what the compiler says about each type (docs/ABI/TypeMetadata.rst, in Swift's own
/// repository; it never changes on Apple's systems). None for what is no enum.
func cases(_ type: Any.Type) -> [String]? {
  let meta = unsafeBitCast(type, to: UnsafeRawPointer.self)
  guard meta.load(as: Int.self) == 0x201 else { return nil }
  let about = meta.load(fromByteOffset: MemoryLayout<Int>.size, as: UnsafeRawPointer.self)
  func follow(_ at: UnsafeRawPointer) -> UnsafeRawPointer { at + Int(at.load(as: Int32.self)) }
  guard (about + 16).load(as: Int32.self) != 0 else { return nil }
  let fields = follow(about + 16)
  let size = Int(fields.load(fromByteOffset: 10, as: UInt16.self))
  let count = Int(fields.load(fromByteOffset: 12, as: UInt32.self))
  return (0..<count).map { String(cString: follow(fields + 16 + $0 * size + 8).assumingMemoryBound(to: CChar.self)) }
}
private func endless(_ type: Any.Type) -> Wrong { Wrong("\(type) has no end: name what it can be, in an enum") }

// MARK: Apart

func apart<A: Encodable>(_ one: A) throws -> Tree {
  switch one {
  case let one as Id: return .id(one.held)
  case let one as Turn: return .turn(one.held)
  case let one as Due: return .due(one.ms)
  case let one as Bool: return .yes(one)
  default: break
  }
  let into = Apart(A.self)
  try one.encode(to: into)
  guard let tree = into.tree else { throw endless(A.self) }
  return tree
}
private final class Apart: Encoder {
  let type: Any.Type
  var tree: Tree?
  let codingPath: [CodingKey] = [], userInfo: [CodingUserInfoKey: Any] = [:]
  init(_ type: Any.Type) { self.type = type }
  func add(_ name: String, _ held: Tree) {
    guard case .all(let tag, let of, let fields) = tree else { return }
    tree = .all(tag: tag, of: of, fields + [Field(name: name, held: held)])
  }
  func container<Key>(keyedBy _: Key.Type) -> KeyedEncodingContainer<Key> {
    tree = .all(tag: nil, of: ObjectIdentifier(type), [])
    return KeyedEncodingContainer(Fields(to: self))
  }
  func unkeyedContainer() -> UnkeyedEncodingContainer { List(to: self) }
  func singleValueContainer() -> SingleValueEncodingContainer { One(to: self) }

  struct Fields<Key: CodingKey>: KeyedEncodingContainerProtocol {
    let to: Apart
    let codingPath: [CodingKey] = []
    func encodeNil(forKey key: Key) { to.add(key.stringValue, .none) }
    func encode<A: Encodable>(_ one: A, forKey key: Key) throws { to.add(key.stringValue, try apart(one)) }
    func encodeIfPresent(_ one: Bool?, forKey key: Key) { to.add(key.stringValue, one.map(Tree.yes) ?? .none) }
    func encodeIfPresent<A: Encodable>(_ one: A?, forKey key: Key) throws {
      to.add(key.stringValue, try one.map(apart) ?? .none)
    }
    func nestedContainer<Inner>(keyedBy _: Inner.Type, forKey key: Key) -> KeyedEncodingContainer<Inner> {
      to.tree = .all(tag: key.stringValue, of: ObjectIdentifier(to.type), [])
      return KeyedEncodingContainer(Fields<Inner>(to: to))
    }
    func nestedUnkeyedContainer(forKey _: Key) -> UnkeyedEncodingContainer { List(to: to) }
    func superEncoder() -> Encoder { to }
    func superEncoder(forKey _: Key) -> Encoder { to }
  }
  struct One: SingleValueEncodingContainer {
    let to: Apart
    let codingPath: [CodingKey] = []
    func encodeNil() { to.tree = Tree.none }
    func encode<A: Encodable>(_ one: A) throws {
      let of = ObjectIdentifier(to.type)
      // Of an enum of texts or numbers. An optional gives what it holds.
      switch one {
      case let one as String where cases(to.type) != nil: to.tree = .word(one, of: of)
      case let one as Int where cases(to.type) != nil: to.tree = .number(Int64(one), of: of)
      case _ where A.self == to.type: throw endless(to.type)
      default: to.tree = try apart(one)
      }
    }
  }
  struct List: UnkeyedEncodingContainer {
    let to: Apart
    let codingPath: [CodingKey] = [], count = 0
    func encodeNil() throws { throw endless(to.type) }
    func encode<A: Encodable>(_: A) throws { throw endless(to.type) }
    func nestedContainer<Inner>(keyedBy _: Inner.Type) -> KeyedEncodingContainer<Inner> { KeyedEncodingContainer(Fields(to: to)) }
    func nestedUnkeyedContainer() -> UnkeyedEncodingContainer { self }
    func superEncoder() -> Encoder { to }
  }
}

// MARK: Together

/// Where the parts of one value come from: picked one after the other, or read from what was saved.
protocol Parts {
  /// Which case it is, of these.
  func tag(_ names: [String]) throws -> String?
  func part(_ name: String) throws -> Self
  func isNone() throws -> Bool
  func id() throws -> String
  func turn() throws -> Int64
  func due() throws -> Int64
  func yes() throws -> Bool
  func word(_ names: [String]) throws -> String
  func number(_ count: Int) throws -> Int64
}

func together<A: Decodable, P: Parts>(_ type: A.Type, _ parts: P) throws -> A {
  func held(_ one: some Any) throws -> A {
    guard let one = one as? A else { throw endless(type) }
    return one
  }
  if type == Id.self { return try held(Id(held: parts.id())) }
  if type == Turn.self { return try held(Turn(held: parts.turn())) }
  if type == Due.self { return try held(Due(ms: parts.due())) }
  if type == Bool.self { return try held(parts.yes()) }
  // Nothing is one of none.
  if let names = cases(type), names.isEmpty { _ = try parts.tag(names) }
  do { return try A(from: Together(type, parts)) } catch is DecodingError {
    throw Wrong("\(type) is not what it is called: a text says the name of its case, and a number counts from 0")
  }
}
private struct Together<P: Parts>: Decoder {
  let type: Any.Type, parts: P
  let codingPath: [CodingKey] = [], userInfo: [CodingUserInfoKey: Any] = [:]
  init(_ type: Any.Type, _ parts: P) { (self.type, self.parts) = (type, parts) }
  func container<Key>(keyedBy _: Key.Type) throws -> KeyedDecodingContainer<Key> {
    // A struct does not ask which case it is.
    let tag = try cases(type).flatMap(parts.tag)
    return KeyedDecodingContainer(Fields(from: self, allKeys: tag.flatMap(Key.init(stringValue:)).map { [$0] } ?? []))
  }
  func unkeyedContainer() throws -> UnkeyedDecodingContainer { throw endless(type) }
  func singleValueContainer() -> SingleValueDecodingContainer { One(from: self) }

  struct Fields<Key: CodingKey>: KeyedDecodingContainerProtocol {
    let from: Together
    let allKeys: [Key]
    let codingPath: [CodingKey] = []
    func contains(_: Key) -> Bool { true }
    func decodeNil(forKey key: Key) throws -> Bool { try from.parts.part(key.stringValue).isNone() }
    func decode<A: Decodable>(_ type: A.Type, forKey key: Key) throws -> A {
      try together(type, from.parts.part(key.stringValue))
    }
    func decodeIfPresent(_: Bool.Type, forKey key: Key) throws -> Bool? { try maybe(Bool.self, key) }
    func decodeIfPresent<A: Decodable>(_: A.Type, forKey key: Key) throws -> A? { try maybe(A.self, key) }
    private func maybe<A: Decodable>(_: A.Type, _ key: Key) throws -> A? {
      let part = try from.parts.part(key.stringValue)
      return try part.isNone() ? nil : together(A.self, part)
    }
    func nestedContainer<Inner>(keyedBy _: Inner.Type, forKey _: Key) -> KeyedDecodingContainer<Inner> {
      KeyedDecodingContainer(Together<P>.Fields<Inner>(from: from, allKeys: []))
    }
    func nestedUnkeyedContainer(forKey _: Key) throws -> UnkeyedDecodingContainer { throw endless(from.type) }
    func superDecoder() -> Decoder { from }
    func superDecoder(forKey _: Key) -> Decoder { from }
  }
  struct One: SingleValueDecodingContainer {
    let from: Together
    let codingPath: [CodingKey] = []
    func decodeNil() -> Bool { (try? from.parts.isNone()) ?? false }
    func decode<A: Decodable>(_ type: A.Type) throws -> A {
      let names = cases(from.type)
      if let names, type == String.self, let word = try from.parts.word(names) as? A { return word }
      if let names, type == Int.self, let number = try Int(from.parts.number(names.count)) as? A { return number }
      // What holds only itself is a number, a text or something made of these.
      if type == from.type { throw endless(type) }
      return try together(type, from.parts)
    }
  }
}

// MARK: Every value

/// Picks: the first of everything, and then on from there, until there is no more.
final class Picks: Parts {
  private struct Nothing: Error {}
  private var way: [(picked: Int, of: Int)] = [], at = 0
  private let with: Tried
  private init(_ with: Tried) { self.with = with }
  private func pick(_ of: Int) throws -> Int {
    guard of > 0 else { throw Nothing() }
    guard at < 100 else { throw Wrong("it holds itself, and has no end") }
    if at == way.count { way.append((0, of)) }
    at += 1
    return way[at - 1].picked
  }
  /// Whether there is another.
  private func next() -> Bool {
    way.removeSubrange(at...)
    at = 0
    while let last = way.popLast() {
      if last.picked + 1 < last.of {
        way.append((last.picked + 1, last.of))
        return true
      }
    }
    return false
  }
  static func all<A: Finite>(_ type: A.Type, _ with: Tried, most: Int) throws -> [A] {
    let picks = Picks(with)
    var all: [A] = []
    repeat {
      do { all.append(try together(type, picks)) } catch is Nothing {}
      if all.count > most { throw Wrong("\(type) can be more than \(most) things: a number, or too much at once") }
    } while picks.next()
    return all
  }
  func tag(_ names: [String]) throws -> String? { names[try pick(names.count)] }
  func part(_: String) -> Picks { self }
  func isNone() throws -> Bool { try pick(2) == 0 }
  func id() throws -> String { letter(try pick(with.ids)) }
  func turn() throws -> Int64 { with.turns[try pick(with.turns.count)] }
  func due() -> Int64 { 0 }
  func yes() throws -> Bool { try pick(2) == 1 }
  func word(_ names: [String]) throws -> String { names[try pick(names.count)] }
  func number(_ count: Int) throws -> Int64 { Int64(try pick(count)) }
}
extension Finite {
  /// Any of it: for `ignores` and `like`, where only the case counts.
  public static var any: Self {
    guard let one = try? together(Self.self, First()) else { fatalError("\(Self.self) is nothing at all") }
    return one
  }
  /// Whether it is in the same case, whatever that holds: `to.like(.sent(until: .any))`.
  public func like(_ other: Self) -> Bool { name(of: self) == name(of: other) }
}
private struct First: Parts {
  func tag(_ names: [String]) -> String? { names.first }
  func part(_: String) -> First { self }
  func isNone() -> Bool { true }
  func id() -> String { letter(0) }
  func turn() -> Int64 { 1 }
  func due() -> Int64 { 0 }
  func yes() -> Bool { false }
  func word(_ names: [String]) -> String { names.first ?? "" }
  func number(_: Int) -> Int64 { 0 }
}
/// The case that it is in.
func name<A: Encodable>(of one: A) -> String? {
  switch try? apart(one) {
  case .all(let tag, _, _): tag
  case .word(let word, _): word
  case .number(let number, _): "\(number)"
  case .yes(let yes): "\(yes)"
  case nil, .none?, .id, .turn, .due: nil
  }
}

// MARK: In words

/// `held`, `@due`, `asked`, `#a`, `!again`: every value says as many words as another in the same case, so that two that differ
/// never say the same.
func words(_ tree: Tree, _ name: String = "", met: (Case) -> Void = { _ in }) -> [String] {
  let named = !name.isEmpty && !name.hasPrefix("_")
  switch tree {
  case .id(let id): return ["#\(id)"]
  case .turn(let turn): return ["~\(turn)"]
  case .due: return ["@due"]
  case .none: return [named ? "no \(name)" : "none"]
  case .yes(let yes): return [named ? (yes ? name : "!\(name)") : "\(yes)"]
  case .word(let word, let of): met(Case(name: word, of: of)); return [word]
  case .number(let number, let of): met(Case(name: "\(number)", of: of)); return ["\(number)"]
  case .all(let tag, let of, let fields):
    if let tag { met(Case(name: tag, of: of)) }
    return (tag.map { [$0] } ?? []) + fields.flatMap { words($0.held, $0.name, met: met) }
  }
}
/// One case of one enum.
struct Case: Hashable { let name: String, of: ObjectIdentifier }

func isId(_ word: String) -> Bool { word.hasPrefix("#") }
func isTurn(_ word: String) -> Bool { word.hasPrefix("~") }
/// The same for two that differ only in which ids they hold: they are told apart by which comes first.
func sameIds(_ all: [String]) -> [String] {
  var held: [String] = []
  return all.map { word in
    guard isId(word) else { return word }
    if !held.contains(word) { held.append(word) }
    return "#\((held.firstIndex(of: word) ?? 0) + 1)"
  }
}
/// And turns by which is older.
func renamed(_ all: [String]) -> [String] {
  let held = Set(all.filter(isTurn)).sorted { (Int64($0.dropFirst()) ?? 0) < (Int64($1.dropFirst()) ?? 0) }
  return sameIds(all).map { word in isTurn(word) ? "~\((held.firstIndex(of: word) ?? 0) + 1)" : word }
}
/// For people: without what is not so.
func said(_ all: [String]) -> String { all.filter { !$0.hasPrefix("!") }.joined(separator: " ") }

// MARK: As JSON

private func quoted(_ text: String) -> String {
  var all = "\""
  for one in text.unicodeScalars {
    switch one {
    case "\"": all += "\\\""
    case "\\": all += "\\\\"
    case "\n": all += "\\n"
    case "\r": all += "\\r"
    case "\t": all += "\\t"
    case "\u{8}": all += "\\b"
    case "\u{c}": all += "\\f"
    case ..<" ": all += "\\u" + String(repeating: "0", count: 4 - String(one.value, radix: 16).count) + String(one.value, radix: 16)
    default: all.unicodeScalars.append(one)
    }
  }
  return all + "\""
}
/// How it is kept.
func json(_ tree: Tree) -> String {
  switch tree {
  case .id(let text), .word(let text, _): quoted(text)
  case .turn(let number), .due(let number), .number(let number, _): "\(number)"
  case .yes(let yes): "\(yes)"
  case .none: "null"
  case .all(let tag, _, let fields):
    "{" + ((tag.map { ["\"_tag\":\(quoted($0))"] } ?? []) + fields.map { "\(quoted($0.name)):\(json($0.held))" }).joined(separator: ",") + "}"
  }
}
/// What was saved: a text may be an id or a word, and a number a turn, a time or a count, until somebody asks for one.
extension Tree: Decodable, Parts {
  init(from decoder: Decoder) throws {
    let one = try decoder.singleValueContainer(), of = ObjectIdentifier(Tree.self)
    if one.decodeNil() { self = .none } else if let yes = try? one.decode(Bool.self) { self = .yes(yes) }
    else if let number = try? one.decode(Int64.self) { self = .number(number, of: of) }
    else if let text = try? one.decode(String.self) { self = .word(text, of: of) }
    else {
      let all = try one.decode([String: Tree].self)
      self = .all(tag: nil, of: of, all.sorted { $0.key < $1.key }.map { Field(name: $0.key, held: $0.value) })
    }
  }
  private func held<A>(_ one: A?) throws -> A { if let one { one } else { throw Wrong("it is something else") } }
  private var number: Int64? {
    switch self {
    case .turn(let number), .due(let number), .number(let number, _): number
    default: nil
    }
  }
  private var text: String? {
    switch self {
    case .id(let text), .word(let text, _): text
    default: nil
    }
  }
  func tag(_: [String]) throws -> String? { if case .all(let tag?, _, _) = self { tag } else { try part("_tag").text } }
  func part(_ name: String) throws -> Tree {
    if case .all(_, _, let fields) = self { try held(fields.first { $0.name == name }?.held) } else { try held(nil) }
  }
  func isNone() -> Bool { self == .none }
  func id() throws -> String { try held(text) }
  func turn() throws -> Int64 { try held(number) }
  func due() throws -> Int64 { try held(number) }
  func yes() throws -> Bool { if case .yes(let yes) = self { yes } else { try held(nil) } }
  func word(_: [String]) throws -> String { try held(text) }
  func number(_: Int) throws -> Int64 { try held(number) }
}
/// Opens what was saved, when it says that and nothing else.
func open<A: Finite>(_ type: A.Type, _ text: String) -> A? {
  func read(_ text: String) -> Tree? { try? JSONDecoder().decode(Tree.self, from: Data(text.utf8)) }
  guard let was = read(text), let one = try? together(type, was), let tree = try? apart(one), read(json(tree)) == was else { return nil }
  return one
}
