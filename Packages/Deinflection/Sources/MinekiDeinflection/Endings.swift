/// Compile forward conjugations once, then look up possible endings by their last kana.
struct Endings {
  struct Ending: Sendable {
    let dictionary: String
    let tag: String
    let allowsEmptyRoot: Bool
    let outerTag: String?
  }

  static let japanese = Endings()
  private(set) var suffixes = SuffixIndex<Ending>()
  // A subsequent pass can only match an auxiliary with a known outer class.
  private(set) var auxiliaries = SuffixIndex<Ending>()
  private(set) var irrealis: [Unicode.Scalar: [(String, String)]] = [:]
  private(set) var plainForms = [("い", "adj-i")]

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
    verb(
      "v1", "る", negative: "", polite: "", te: "て",
      other: ["れば", "よう", "ろ", "よ", "られる", "させる", "れる"])
    verb(
      "vs-i", "する", negative: "し", polite: "し", te: "して",
      other: ["すれば", "しよう", "しろ", "せよ", "される", "させる"], standalone: true)
    verb(
      "vs-s", "する", negative: "し", polite: "し", te: "して",
      other: ["すれば", "しよう", "しろ", "せよ", "される", "させる", "せられる"])
    verb(
      "vz", "ずる", negative: "じ", polite: "じ", te: "じて",
      other: ["ずれば", "じよう", "じろ", "ぜよ", "じられる", "じさせる"])
    verb(
      "vk", "くる", negative: "こ", polite: "き", te: "きて",
      other: ["くれば", "こよう", "こい", "こられる", "こさせる", "これる"], standalone: true)
    verb(
      "vk", "来る", negative: "来", polite: "来", te: "来て",
      other: ["来れば", "来よう", "来い", "来られる", "来させる", "来れる"], standalone: true)
    verb(
      "v5aru", "る", negative: "ら", polite: "い", te: "って",
      other: ["い", "れば", "ろう", "られる", "らせる"])
    register("v5aru", "る", ["り", "ります", "りました", "りません", "りませんでした"])
    // In casual speech the r before a negative may assimilate to n.
    register("v5r", "る", ["んない", "んなかった", "んなきゃ", "んなくちゃ"])
    register("adj-i", "らない", ["んない", "んなかった", "んなくて"])
    register("vs-i", "する", ["すべき", "すべく", "すべきだ"], standalone: true)
    register("vz", "ずる", ["じれる"], outer: "v1")
    // Loss of the nasal before a polite negative, as in colloquial -imasen.
    register("v5m", "む", ["いません", "いませんでした"])
    register(
      "v5r", "ござる", ["ございます", "ございました", "ございません", "ございませんでした"],
      standalone: true)
    register("vs-i", "する", ["すんな"], standalone: true)
    register("vs-s", "する", ["すんな"])
    register("v5r", "る", ["んな"])
    register("v1", "る", ["んな"])
    // Literary ra-hen attributive and the short form of suru compounds.
    register("vr", "り", ["る", "れ", "らず"])
    register("vs-c", "す", ["し", "して", "した", "せず", "せば"])
    register("vs-c", "す", ["される", "させる"], outer: "v1")
    adjectives()
  }

  private mutating func adjectives() {
    // Literary attributive -ki can correspond to a modern -i headword.
    register("adj-i", "い", ["き"])
    register("adj-ku", "し", ["き", "く", "けれ", "からず", "かり", "かる"])
    register("adj-shiku", "し", ["しき", "しく", "しけれ", "しからず", "しかり", "しかる"])
    // Polite u-onbin changes -aku to -ō and -shiku to -shū.
    for (a, o) in zip("あかがさざただなはばぱまやらわ", "おこごそぞとどのほぼぽもよろお") {
      register("adj-i", String(a) + "い", [String(o) + "う"])
    }
    register("adj-i", "しい", ["しゅう"])
    register("adj-i", "い", ["かっ", "そうだ", "そうな", "そうで", "そうでした", "そうだった"])
    register(
      "adj-na", "",
      [
        "な", "なら", "で", "だ", "です", "でした", "だった", "だったら",
        "ではない", "ではなかった", "じゃない", "じゃなかった", "ではありません",
      ])
    register(
      "adj-i", "い",
      [
        "く", "くて", "かった", "かったら", "かったり", "ければ",
        "くない", "くなかった", "くなければ", "くありませんでした",
        "そう", "さ", "くありません", "くても", "さそう", "くなさそう", "くなくて", "くなかったら", "くなかったり", "くって", "くねえ", "くねー",
        "かったろう", "そうに", "くば",
      ])
    register("adj-i", "い", ["すぎる"], outer: "v1")
    register("adj-i", "い", ["がる"], outer: "v5r")

    // Informal vowel fusion, e.g. /ai/ and /oi/ can both become a long /e/.
    for (original, fused) in [
      ("あかがさざただなはばぱまやらわ", "えけげせぜてでねへべぺめえれえ"),
      ("おこごそぞとどのほぼぽもよろ", "えけげせぜてでねへべぺめえれ"),
    ] {
      for (short, long) in zip(original, fused) {
        let forms = ["え", "ぇ", "ー"].map { String(long) + $0 }
        register("adj-i", String(short) + "い", forms)
      }
    }
    register("adj-i", "い", ["え", "ぇ", "ー"])
  }

  private mutating func godan(
    _ tag: String, _ u: String, _ a: String, _ i: String, _ e: String, _ o: String, _ te: String
  ) {
    // Tolerate an a-row stem in place of the i-row before an imperative
    // polite ending in nonstandard writing.
    register(tag, u, [a + "ませ"])
    if let kana = a.unicodeScalars.first { irrealis[kana, default: []].append((u, tag)) }
    verb(
      tag, u, negative: a, polite: i, te: te,
      other: [e, e + "ば", o + "う", e + "る", a + "れる", a + "せる", a + "される"])
  }

  private mutating func verb(
    _ tag: String, _ dictionary: String, negative: String, polite: String, te: String,
    other: [String], standalone: Bool = false
  ) {
    plainForms.append((dictionary, tag))
    let past = String(te.dropLast()) + (te.last == "で" ? "だ" : "た")
    let negativeForms = [
      "ない", "なかった", "なくて", "なければ", "なきゃ", "ないで", "ん", "なく", "なくちゃ", "ねえ", "なかったら", "なかったり", "なけりゃ",
      "ないと", "なければならない",
    ]
    let classicalStem = dictionary == "する" ? "せ" : (dictionary == "ずる" ? "ぜ" : negative)
    let politeForms = ["ます", "ました", "ません", "ませんでした", "ましょう"]
    func add(_ endings: [String], outer: String? = nil) {
      register(tag, dictionary, endings, standalone: standalone, outer: outer)
    }

    if !polite.isEmpty { add([polite]) }
    add(other.filter { !$0.hasSuffix("る") })
    add(other.filter { $0.hasSuffix("う") }.map { $0 + "とする" }, outer: "vs-i")
    add(other.filter { $0.hasSuffix("る") }, outer: "v1")
    add([te, past, past + "ら", past + "り", dictionary + "な"])
    add(["ず", "ずに", "ざる", "ぬ"].map { classicalStem + $0 })
    // A segmented negative may end before the adjective inflection.
    add([negative + "な"])
    add(negativeForms.map { negative + $0 })
    add(["ないでください", "ないで下さい", "ないでほしい", "なかっ"].map { negative + $0 })
    add([classicalStem + "ねば"])
    add([classicalStem + "しめる"], outer: "v1")
    add([polite + "な"])
    for contraction in ["なきゃ", "なくちゃ", "ないと", "なければ"] {
      add(Self.obligation.map { negative + contraction + $0 })
    }
    add(politeForms.flatMap { [polite + $0, polite + $0 + "か"] })
    add(["ませ", "ますた", "なさい", "まして", "ましたら", "ま〜す", "ま～す"].map { polite + $0 })
    add(
      ["たい", "やすい", "易い", "にくい", "難い", "づらい", "辛い", "がましい"].map { polite + $0 },
      outer: "adj-i")
    add([polite + "たがる"], outer: "v5r")
    add(["そう", "そうだ", "そうです", "そうに", "そうな", "そうで", "そうだった"].map { polite + $0 })
    add(["すぎる", "過ぎる", "始める", "はじめる", "続ける", "つづける"].map { polite + $0 }, outer: "v1")
    add([polite + "終わる", polite + "おわる"], outer: "v5r")
    // Humble constructions can be segmented after the honorific prefix.
    add([polite + "する"], outer: "vs-i")
    add(["ください", "下さい", "でない", "ではない", "でき", "出来"].map { polite + $0 })
    add([polite + "できる", polite + "出来る"], outer: "v1")
    add([polite + "いただく", polite + "頂く"], outer: "v5k")
    add([polite + "いたす", polite + "致す"], outer: "v5s")

    // Auxiliary verbs follow the te-form. Contractions preserve voicing.
    let voiced = te.last == "で"
    let base = String(te.dropLast())
    if base.hasSuffix("っ") || base.hasSuffix("ん") { add([base]) }
    // -te iku contracts to -teku, -te iru no to -ten no. Preserve
    // voicing in the prohibition -cha/-ja just as in the completive.
    add(["ください", "下さい", "も", "くんない", "んの", "んだ", "んだよ", "んじゃない"].map { te + $0 })
    add([te + "く"], outer: "v5k-s")
    add([te + "っちゃう"], outer: "v5u")
    add([base + (voiced ? "じゃ" : "ちゃ")])
    add(Self.obligation.map { base + (voiced ? "じゃ" : "ちゃ") + $0 })
    add([te + "ほしい", te + "欲しい"], outer: "adj-i")
    add([te + "いく", te + "行く"], outer: "v5k-s")
    add([te + "くる", te + "来る"], outer: "vk")
    add([te + "ある"], outer: "v5r-i")
    add(["いる", "る", "みる", "くれる", "あげる"].map { te + $0 }, outer: "v1")
    add([te + "くださる", te + "下さる"], outer: "v5aru")
    add([te + "いただく", te + "頂く", te + "おく", base + (voiced ? "どく" : "とく")], outer: "v5k")
    add(
      [
        te + "しまう", te + "もらう", base + (voiced ? "じゃう" : "ちゃう"),
        base + (voiced ? "じまう" : "ちまう"),
      ], outer: "v5u")
  }

  private static let obligation = ["いけない", "ならない", "だめ", "ダメ", "駄目"]

  private mutating func register(
    _ tag: String, _ dictionary: String, _ surfaces: [String], standalone: Bool = false,
    outer: String? = nil
  ) {
    for surface in surfaces {
      precondition(!surface.isEmpty)
      let ending = Ending(
        dictionary: dictionary, tag: tag,
        allowsEmptyRoot: standalone, outerTag: outer)
      suffixes.insert(surface, ending)
      if outer != nil { auxiliaries.insert(surface, ending) }
    }
  }
}
