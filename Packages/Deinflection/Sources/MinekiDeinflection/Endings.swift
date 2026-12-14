/// Compile forward conjugations once, then look up possible endings by their last kana.
struct Endings {
  struct Ending: Sendable {
    let surface: String
    let dictionary: String
    let tag: String
    let allowsEmptyRoot: Bool
  }

  static let byLast = Dictionary(grouping: Endings().forms, by: { $0.surface.last })
  private var forms: [Ending] = []

  private init() {
    godan("v5u", "う", "わ", "い", "え", "お", "って")
    godan("v5k", "く", "か", "き", "け", "こ", "いて")
    godan("v5g", "ぐ", "が", "ぎ", "げ", "ご", "いで")
    godan("v5s", "す", "さ", "し", "せ", "そ", "して")
    godan("v5t", "つ", "た", "ち", "て", "と", "って")
    godan("v5n", "ぬ", "な", "に", "ね", "の", "んで")
    godan("v5b", "ぶ", "ば", "び", "べ", "ぼ", "んで")
    godan("v5m", "む", "ま", "み", "め", "も", "んで")
    godan("v5r", "る", "ら", "り", "れ", "ろ", "って")
    godan("v5k-s", "く", "か", "き", "け", "こ", "って")
    godan("v5u-s", "う", "わ", "い", "え", "お", "うて")
    godan("v5r-i", "る", "ら", "り", "れ", "ろ", "って")
    verb("v1", "る", negative: "", polite: "", te: "て",
         other: ["れば", "よう", "ろ", "よ", "られる", "させる", "れる"])
    verb("vs-i", "する", negative: "し", polite: "し", te: "して",
         other: ["すれば", "しよう", "しろ", "せよ", "される", "させる"], standalone: true)
    verb("vk", "くる", negative: "こ", polite: "き", te: "きて",
         other: ["くれば", "こよう", "こい", "こられる", "こさせる", "これる"], standalone: true)
    verb("vk", "来る", negative: "来", polite: "来", te: "来て",
         other: ["来れば", "来よう", "来い", "来られる", "来させる", "来れる"], standalone: true)
    register("adj-i", "い", ["く", "くて", "かった", "かったら", "かったり", "ければ",
                              "くない", "くなかった", "くなければ", "くありませんでした",
                              "そう", "さ", "がる", "すぎる"])
  }

  private mutating func godan(
    _ tag: String, _ u: String, _ a: String, _ i: String, _ e: String, _ o: String, _ te: String
  ) {
    verb(tag, u, negative: a, polite: i, te: te,
         other: [e, e + "ば", o + "う", e + "る", a + "れる", a + "せる", a + "される"])
  }

  private mutating func verb(
    _ tag: String, _ dictionary: String, negative: String, polite: String, te: String,
    other: [String], standalone: Bool = false
  ) {
    let past = String(te.dropLast()) + (te.last == "で" ? "だ" : "た")
    let negativeForms = ["ない", "なかった", "なくて", "なければ", "なきゃ", "ないで", "ん"]
    let politeForms = ["ます", "ました", "ません", "ませんでした", "ましょう", "たい", "すぎる"]
    register(tag, dictionary, other + [te, past, past + "ら", past + "り", dictionary + "な"]
      + negativeForms.map { negative + $0 } + politeForms.map { polite + $0 },
      standalone: standalone)
  }

  private mutating func register(
    _ tag: String, _ dictionary: String, _ surfaces: [String], standalone: Bool = false
  ) {
    for surface in surfaces {
      forms.append(Ending(surface: surface, dictionary: dictionary, tag: tag,
                          allowsEmptyRoot: standalone))
    }
  }
}
