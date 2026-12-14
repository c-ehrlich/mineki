/// Standard full-width hiragana and katakana occupy parallel Unicode ranges.
enum Kana {
  private static let offset: UInt32 = 0x60

  static func hiraganaReading(_ text: String) -> String? {
    guard let first = text.unicodeScalars.first, ("ァ"..."ヶ").contains(first) else { return nil }
    var reading = ""
    for scalar in text.unicodeScalars {
      switch scalar {
      case "ァ"..."ヶ":
        reading.unicodeScalars.append(Unicode.Scalar(scalar.value - offset)!)
      case "ぁ"..."ゖ", "ー":
        reading.unicodeScalars.append(scalar)
      default:
        return nil
      }
    }
    return reading
  }

  static func katakana(_ text: String) -> String {
    var result = ""
    for scalar in text.unicodeScalars {
      if ("ぁ"..."ゖ").contains(scalar) {
        result.unicodeScalars.append(Unicode.Scalar(scalar.value + offset)!)
      } else {
        result.unicodeScalars.append(scalar)
      }
    }
    return result
  }
}
