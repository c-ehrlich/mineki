/// Compile forward conjugations once, then look up possible endings by their last kana.
struct Endings {
  struct Ending: Sendable {
    let surface: String
    let dictionary: String
    let tag: String
    let allowsEmptyRoot: Bool
    let outerTag: String?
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
    verb("vs-s", "する", negative: "し", polite: "し", te: "して",
         other: ["すれば", "しよう", "しろ", "せよ", "される", "させる", "せられる"])
    verb("vz", "ずる", negative: "じ", polite: "じ", te: "じて",
         other: ["ずれば", "じよう", "じろ", "ぜよ", "じられる", "じさせる"])
    verb("vk", "くる", negative: "こ", polite: "き", te: "きて",
         other: ["くれば", "こよう", "こい", "こられる", "こさせる", "これる"], standalone: true)
    verb("vk", "来る", negative: "来", polite: "来", te: "来て",
         other: ["来れば", "来よう", "来い", "来られる", "来させる", "来れる"], standalone: true)
    verb("v5aru", "る", negative: "ら", polite: "い", te: "って",
         other: ["い", "れば", "ろう", "られる", "らせる"])
    register("v5aru", "る", ["り"])
    register("v5r", "ござる", ["ございます", "ございました", "ございません", "ございませんでした"],
             standalone: true)
    register("vs-i", "する", ["すんな", "せず", "せずに", "せざる"], standalone: true)
    register("vs-s", "する", ["すんな", "せず", "せずに", "せざる"])
    register("v5r", "る", ["んな"])
    register("v1", "る", ["んな"])
    register("adj-na", "", ["な", "なら", "で", "だ", "です", "でした", "だった", "だったら",
                           "ではない", "ではなかった", "じゃない", "じゃなかった", "ではありません"])
    register("adj-i", "い", ["く", "くて", "かった", "かったら", "かったり", "ければ",
                              "くない", "くなかった", "くなければ", "くありませんでした",
                              "そう", "さ", "くありません", "くても", "さそう", "くなさそう"])
    register("adj-i", "い", ["すぎる"], outer: "v1")
    register("adj-i", "い", ["がる"], outer: "v5r")

    // Informal vowel fusion, e.g. /ai/ and /oi/ can both become a long /e/.
    for (short, long) in zip("あかがさざただなはばぱまやらわ", "えけげせぜてでねへべぺめえれえ") {
      let forms = ["え", "ぇ", "ー"].map { String(long) + $0 }
      register("adj-i", String(short) + "い", forms)
    }
    for (short, long) in zip("おこごそぞとどのほぼぽもよろ", "えけげせぜてでねへべぺめえれ") {
      let forms = ["え", "ぇ", "ー"].map { String(long) + $0 }
      register("adj-i", String(short) + "い", forms)
    }
    register("adj-i", "い", ["え", "ぇ", "ー"])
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
    let negativeForms = ["ない", "なかった", "なくて", "なければ", "なきゃ", "ないで", "ん", "なく", "なくちゃ", "ず", "ずに", "ねえ", "ざる", "なければならない"]
    let politeForms = ["ます", "ました", "ません", "ませんでした", "ましょう", "なさい"]
    func add(_ endings: [String], outer: String? = nil) {
      register(tag, dictionary, endings, standalone: standalone, outer: outer)
    }

    if !polite.isEmpty { add([polite]) }
    add(other.filter { !$0.hasSuffix("る") })
    add(other.filter { $0.hasSuffix("う") }.map { $0 + "とする" }, outer: "vs-i")
    add(other.filter { $0.hasSuffix("る") }, outer: "v1")
    add([te, past, past + "ら", past + "り", dictionary + "な"])
    add(negativeForms.map { negative + $0 })
    add(politeForms.map { polite + $0 })
    add([polite + "たい", polite + "やすい", polite + "易い", polite + "にくい"], outer: "adj-i")
    add([polite + "たがる"], outer: "v5r")
    add([polite + "すぎる"], outer: "v1")

    // Auxiliary verbs follow the te-form. Contractions preserve voicing.
    let voiced = te.last == "で"
    let base = String(te.dropLast())
    if base.hasSuffix("っ") { add([base]) }
    add([te + "ください", te + "ほしい"])
    add(["いる", "る", "みる", "くれる", "あげる"].map { te + $0 }, outer: "v1")
    add([te + "くださる", te + "下さる"], outer: "v5aru")
    add([te + "いただく", te + "おく", base + (voiced ? "どく" : "とく")], outer: "v5k")
    add([te + "しまう", te + "もらう", base + (voiced ? "じゃう" : "ちゃう"),
         base + (voiced ? "じまう" : "ちまう")], outer: "v5u")
  }

  private mutating func register(
    _ tag: String, _ dictionary: String, _ surfaces: [String], standalone: Bool = false, outer: String? = nil
  ) {
    for surface in surfaces {
      forms.append(Ending(surface: surface, dictionary: dictionary, tag: tag,
                          allowsEmptyRoot: standalone, outerTag: outer))
    }
  }
}
