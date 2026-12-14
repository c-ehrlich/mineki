/// A reversed trie. Visit only suffixes that really occur, sharing the walk
/// between short and long endings. Character boundaries preserve composed kana.
struct SuffixIndex<Value: Sendable>: Sendable {
  private struct Node: Sendable {
    var next: [Character: Int] = [:]
    var values: [Value] = []
  }
  private var nodes = [Node()]

  mutating func insert(_ suffix: String, _ value: Value) {
    var position = 0
    for character in suffix.reversed() {
      if let next = nodes[position].next[character] {
        position = next
      } else {
        let next = nodes.count
        nodes[position].next[character] = next
        nodes.append(Node())
        position = next
      }
    }
    nodes[position].values.append(value)
  }

  func visit(_ text: String, _ body: (Substring, Value) -> Void) {
    var index = text.endIndex
    var position = 0
    while index > text.startIndex {
      text.formIndex(before: &index)
      guard let next = nodes[position].next[text[index]] else { return }
      position = next
      for value in nodes[position].values { body(text[..<index], value) }
    }
  }
}
