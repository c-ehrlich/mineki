import MinekiDeinflection
import Testing

private let engine: any Deinflector = JapaneseDeinflector()

@Test func spanContract() {
  #expect(engine.candidates(for: "").isEmpty)
  #expect(engine.candidates(for: "Swift") == [Candidate(lemma: "Swift", partOfSpeech: nil)])
  for input in ["🌿摘みました", "慌てさせられそうです", "発表します", "はしった"] {
    let candidates = engine.candidates(for: input)
    #expect(candidates.first == Candidate(lemma: input, partOfSpeech: nil))
    #expect(candidates.dropFirst().allSatisfy { $0.partOfSpeech != nil && !$0.lemma.isEmpty })
    #expect(candidates.count == Set(candidates).count)
    #expect(candidates == engine.candidates(for: input))
  }
}

@Test func recoverParadigms() {
  let examples = [
    ("拾わなかったら", "拾う", "v5u"),
    ("響いても", "響く", "v5k"),
    ("稼いでくれた", "稼ぐ", "v5g"),
    ("崩したい", "崩す", "v5s"),
    ("育ったり", "育つ", "v5t"),
    ("死ぬな", "死ぬ", "v5n"),
    ("叫んじまう", "叫ぶ", "v5b"),
    ("進まされていた", "進む", "v5m"),
    ("踊ろうとした", "踊る", "v5r"),
    ("通り過ぎました", "通る", "v5r"),
    ("編み続けた", "編む", "v5m"),
    ("逃げられそうです", "逃げる", "v1"),
    ("退避せずに", "退避する", "vs-i"),
    ("動じなければ", "動ずる", "vz"),
    ("連れてきた", "連れてくる", "vk"),
    ("持って来てくれた", "持つ", "v5t"),
    ("向かっていった", "向かう", "v5u"),
    ("慌てさせられたくなかった", "慌てる", "v1"),
    ("届いてほしかった", "届く", "v5k"),
    ("眩しくなかったら", "眩しい", "adj-i"),
    ("おせえ", "おそい", "adj-i"),
    ("丁寧ではなかった", "丁寧", "adj-na"),
    ("届くかもしれない", "届く", "v5k"),
    ("泊まるようだ", "泊まる", "v5r"),
  ]
  for (surface, lemma, tag) in examples {
    let expected = Candidate(lemma: lemma, partOfSpeech: tag)
    #expect(engine.candidates(for: surface).contains(expected), "Missing \(lemma) for \(surface)")
  }
}

@Test func keepAlternativeAnalyses() {
  let forms = engine.candidates(for: "解けた")
  #expect(forms.contains(Candidate(lemma: "解く", partOfSpeech: "v5k")))
  #expect(forms.contains(Candidate(lemma: "解ける", partOfSpeech: "v1")))
  let sameSpelling = engine.candidates(for: "行かなかった").filter { $0.lemma == "行く" }
  #expect(Set(sameSpelling.compactMap(\.partOfSpeech)).isSuperset(of: ["v5k", "v5k-s"]))
}

@Test func rejectMismatchedVoicingAndInvalidStems() {
  #expect(!engine.candidates(for: "選んちゃう").contains(Candidate(lemma: "選ぶ", partOfSpeech: "v5b")))
  #expect(!engine.candidates(for: "わた").contains(Candidate(lemma: "わる", partOfSpeech: "v1")))
  #expect(!engine.candidates(for: "た").contains(Candidate(lemma: "る", partOfSpeech: "v1")))
}

@Test func boundedExpansion() {
  let input = "畳んで" + String(repeating: "みて", count: 200) + "みた"
  let forms = engine.candidates(for: input)
  #expect(forms.count <= 128)
  #expect(forms.first?.lemma == input)
}

@Test func recoverClauseAndRegisterVariants() {
  let examples = [
    ("並べば良いです", "並ぶ", "v5b"),
    ("急いだらいいじゃない", "急ぐ", "v5g"),
    ("育てるべく", "育てる", "v1"),
    ("帰れるよう", "帰る", "v5r"),
    ("進みづらかった", "進む", "v5m"),
    ("待ち下さい", "待つ", "v5t"),
    ("呼んで頂けませんか", "呼ぶ", "v5b"),
    ("預けできます", "預ける", "v1"),
    ("嬉しそうでした", "嬉しい", "adj-i"),
    ("ありがとう", "ありがたい", "adj-i"),
    ("楽しゅう", "楽しい", "adj-i"),
    ("近からず", "近し", "adj-ku"),
    ("美しき", "美し", "adj-shiku"),
    ("動い", "動く", "v5k"),
    ("長かっ", "長い", "adj-i"),
    ("うれし", "うれしい", "adj-i"),
    ("眠れな", "眠れる", "v1"),
  ]
  for (surface, lemma, tag) in examples {
    let expected = Candidate(lemma: lemma, partOfSpeech: tag)
    #expect(engine.candidates(for: surface).contains(expected), "Missing \(lemma) for \(surface)")
  }
}

@Test func preserveKatakanaAcrossInflectionLayers() {
  let surfaces = ["キメて", "キメタ", "キメチャッタ", "キメテシマッタ"]
  for surface in surfaces {
    let forms = engine.candidates(for: surface)
    #expect(forms.first == Candidate(lemma: surface, partOfSpeech: nil))
    #expect(forms.contains(Candidate(lemma: "キメル", partOfSpeech: "v1")))
    #expect(!forms.contains(where: { $0.lemma == "きめる" }))
    #expect(Set(forms).count == forms.count)
    #expect(forms.count <= 128)
  }
  let mixed = engine.candidates(for: "キメて")
  #expect(mixed.contains(Candidate(lemma: "キメる", partOfSpeech: "v1")))
}
