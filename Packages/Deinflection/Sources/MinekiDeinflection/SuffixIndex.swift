/// A reversed trie. Visit only suffixes that really occur, sharing the walk
/// between short and long endings. The grammar uses normalized Japanese text.
struct SuffixIndex<Value: Sendable>: Sendable {
  private struct Node: Sendable {
    var next: [Unicode.Scalar: Int] = [:]
    var values: [Value] = []
  }
  private var nodes = [Node()]
  // Most visits start with a hiragana. A direct first step avoids a
  // dictionary probe on every candidate, including unmatched suffixes.
  private var initial = Array(repeating: 0, count: 0x60)
  private static func slot(_ scalar: Unicode.Scalar) -> Int? {
    let index = Int(scalar.value) - 0x3040
    return (0..<0x60).contains(index) ? index : nil
  }

  mutating func insert(_ suffix: String, _ value: Value) {
    var position = 0
    for character in suffix.unicodeScalars.reversed() {
      if let next = nodes[position].next[character] {
        position = next
      } else {
        let next = nodes.count
        nodes[position].next[character] = next
        if position == 0, let slot = Self.slot(character) { initial[slot] = next }
        nodes.append(Node())
        position = next
      }
    }
    nodes[position].values.append(value)
  }

  func visit(_ text: String, _ body: (Substring, Value) -> Void) {
    let scalars = text.unicodeScalars
    var index = scalars.endIndex
    var position = 0
    while index > scalars.startIndex {
      scalars.formIndex(before: &index)
      let scalar = scalars[index]
      if position == 0, let slot = Self.slot(scalar) {
        position = initial[slot]
        if position == 0 { return }
      } else {
        guard let next = nodes[position].next[scalar] else { return }
        position = next
      }
      for value in nodes[position].values { body(text[..<index], value) }
    }
  }
}
