import AVFoundation
import SwiftData
import Testing
import UIKit

@testable import Mineki

#if canImport(ImagePlayground)
  import ImagePlayground
#endif

@MainActor
struct CaptureTests {
  @Test func sampleEntriesAreScopedToTheStudyLanguage() async throws {
    let lookup = SampleDictionary()
    for language in StudyLanguage.allCases {
      for word in language.examples {
        let draft = CardDraft(language: language, word: word)
        let meanings = try await draft.entries(using: lookup)
        #expect(!meanings.isEmpty)
      }
    }
    var draft = CardDraft(word: " มะม่วง\n", meaning: "At the market", photo: Data([1]))
    draft.choices = DefinitionChoices(entries: try await draft.entries(using: lookup))
    #expect(draft.selected == ["mango", "mango tree"])
    draft.changeLookup(word: "มะม่วง", language: .thai)
    #expect(draft.selected.count == 2)
    draft.changeLookup(word: "มะม่วง", language: .english)
    #expect(draft.selected.isEmpty)
    #expect(draft.meaning == "At the market")
    #expect(draft.photo == Data([1]))
    let missing = try await draft.entries(using: lookup)
    #expect(missing.isEmpty)
  }

  @Test func draftSurvivesReopeningAndFinishesInPlace() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let config = ModelConfiguration(
      url: folder.appending(path: "Test.store"), cloudKitDatabase: .none)
    let draft = CardDraft(
      sentence: "มะม่วงลูกนี้หวานอร่อยมาก", photo: Data(repeating: 123, count: 200_000),
      recording: Data([2, 3, 4]))
    do {
      let container = try ModelContainer(for: LocalCard.self, configurations: config)
      let context = container.mainContext
      #expect(throws: (any Error).self) {
        try LocalCard.save(CardDraft(word: "   "), finishing: false, replacing: nil, in: context)
      }
      #expect(throws: (any Error).self) {
        try LocalCard.save(draft, finishing: true, replacing: nil, in: context)
      }
      try LocalCard.save(draft, finishing: false, replacing: nil, in: context)
    }
    let container = try ModelContainer(for: LocalCard.self, configurations: config)
    let context = container.mainContext
    let fetch = FetchDescriptor<LocalCard>()
    let saved = try #require(try context.fetch(fetch).first)
    #expect(saved.isDraft)
    #expect(saved.content == draft)
    var updated = saved.content
    updated.word = "  มะม่วง "
    updated.selected = ["mango"]
    updated.meaning = "At the market"
    try LocalCard.save(updated, finishing: true, replacing: saved, in: context)
    let items = try context.fetch(fetch)
    #expect(items.count == 1)
    let card = try #require(items.first)
    #expect(!card.isDraft)
    updated.word = "มะม่วง"
    #expect(card.content == updated)
  }

  @Test func imagePromptRequiresASentenceAndUsesItsCurrentTranslation() {
    var draft = CardDraft(word: "แมว", sentence: " \n", translation: "Stale translation")
    #expect(draft.imagePrompt == nil)
    draft.sentence = " แมวหลับอยู่\n"
    #expect(draft.imagePrompt == "แมวหลับอยู่")
    draft.translation = "  A cat is sleeping.\n"
    #expect(draft.imagePrompt == "A cat is sleeping.")
    draft.translation = " \n"
    #expect(draft.imagePrompt == "แมวหลับอยู่")
    draft.language = .english
    draft.sentence = " A boat drifted across the lake. "
    #expect(draft.imagePrompt == "A boat drifted across the lake.")
  }

  @Test func realisticUsesADescriptionAndDrawnStylesKeepTheSentence() {
    let sentence = "A boat drifted across the lake."
    let realistic = SentenceImageStyle.realistic.prompt(for: sentence)
    #expect(realistic.contains("photorealistic"))
    #expect(realistic.contains(sentence))
    for style in [SentenceImageStyle.cartoon, .illustration, .sketch] {
      #expect(style.prompt(for: sentence) == sentence)
    }
    #if compiler(>=6.1) && canImport(ImagePlayground)
      if #available(iOS 18.4, *) {
        #expect(SentenceImageStyle.cartoon.preset == .animation)
        #expect(SentenceImageStyle.illustration.preset == .illustration)
        #expect(SentenceImageStyle.sketch.preset == .sketch)
      }
      if #available(iOS 27, *) {
        #expect(SentenceImageStyle.choices.contains(.realistic))
        #if compiler(>=6.4)
          #expect(SentenceImageStyle.realistic.preset == .any)
        #endif
      } else if #available(iOS 18.4, *) {
        #expect(SentenceImageStyle.choices == [.cartoon, .illustration, .sketch])
      } else {
        #expect(SentenceImageStyle.choices.isEmpty)
      }
    #endif
  }

  @Test func generatedImageSurvivesTemporaryFileRemovalAndBecomesAJPEG() async throws {
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let renderer = UIGraphicsImageRenderer(size: CGSize(width: 128, height: 128))
    let original = renderer.pngData { ctx in
      UIColor.orange.setFill()
      ctx.fill(CGRect(x: 0, y: 0, width: 128, height: 128))
    }
    try original.write(to: url)
    let bytes = try #require(ContextPhoto.takeGeneratedImage(at: url))
    #expect(!FileManager.default.fileExists(atPath: url.path))
    let jpeg = try #require(await ContextPhoto.thumbnail(bytes))
    #expect(jpeg.starts(with: [0xff, 0xd8, 0xff]))
    #expect(jpeg.count <= ContextPhoto.maxBytes)
    #expect(ContextPhoto.takeGeneratedImage(at: url) == nil)
  }

  @Test func downsamplesLibraryImagesAndRejectsInvalidData() async throws {
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let renderer = UIGraphicsImageRenderer(size: CGSize(width: 2000, height: 1000), format: format)
    let original = renderer.pngData { ctx in
      UIColor.blue.setFill()
      ctx.fill(CGRect(x: 0, y: 0, width: 2000, height: 1000))
    }
    let bytes = await ContextPhoto.thumbnail(original)
    let jpeg = try #require(bytes)
    #expect(jpeg.starts(with: [0xff, 0xd8, 0xff]))
    let image = try #require(UIImage(data: jpeg))
    #expect(image.size == CGSize(width: 1200, height: 600))
    let invalid = await ContextPhoto.thumbnail(Data([1]))
    #expect(invalid == nil)
  }

  @Test func cameraPhotoRespectsOrientationAndPixelScale() async throws {
    let format = UIGraphicsImageRendererFormat()
    format.scale = 2
    let renderer = UIGraphicsImageRenderer(size: CGSize(width: 800, height: 600), format: format)
    let source = renderer.image { context in
      context.fill(CGRect(x: 0, y: 0, width: 800, height: 600))
    }
    let camera = UIImage(cgImage: try #require(source.cgImage), scale: 2, orientation: .right)
    let bytes = await ContextPhoto.thumbnail(camera)
    let jpeg = try #require(bytes)
    #expect(jpeg.starts(with: [0xff, 0xd8, 0xff]))
    let image = try #require(UIImage(data: jpeg))
    #expect(image.size == CGSize(width: 900, height: 1200))
  }

  @Test func detailedPhotoIsReencodedUnderTheSizeLimit() async throws {
    // Random pixels are the worst case for JPEG, like a busy street photo.
    var generator = SystemRandomNumberGenerator()
    let width = 1600
    let height = 1200
    var pixels = [UInt8](repeating: 255, count: width * height * 4)
    for index in pixels.indices where index % 4 != 3 {
      pixels[index] = UInt8.random(in: 0...255, using: &generator)
    }
    let image = try pixels.withUnsafeMutableBytes { buffer in
      let context = try #require(
        CGContext(
          data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
          bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
      return UIImage(cgImage: try #require(context.makeImage()))
    }
    let jpeg = try #require(await ContextPhoto.thumbnail(image))
    #expect(jpeg.count <= ContextPhoto.maxBytes)
    let decoded = try #require(UIImage(data: jpeg))
    #expect(decoded.size.width <= 1200 && decoded.size.width / decoded.size.height == 4 / 3)
  }

  @Test func smallLibraryJPEGKeepsItsDimensions() async throws {
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let size = CGSize(width: 240, height: 320)
    let renderer = UIGraphicsImageRenderer(size: size, format: format)
    let original = renderer.jpegData(withCompressionQuality: 1) { context in
      context.fill(CGRect(origin: .zero, size: size))
    }
    let bytes = await ContextPhoto.thumbnail(original)
    let jpeg = try #require(bytes)
    let image = try #require(UIImage(data: jpeg))
    #expect(image.size == size)
  }

  static func silentRecording() throws -> Data {
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).m4a")
    defer { try? FileManager.default.removeItem(at: url) }
    do {
      let file = try AVAudioFile(
        forWriting: url,
        settings: [
          AVFormatIDKey: kAudioFormatMPEG4AAC,
          AVSampleRateKey: 44_100,
          AVNumberOfChannelsKey: 1,
        ])
      let buffer = try #require(
        AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 44100))
      buffer.frameLength = 44100
      buffer.floatChannelData?[0].update(repeating: 0, count: 44100)
      try file.write(from: buffer)
    }
    return try Data(contentsOf: url)
  }

  @Test func recordingDataCanBePlayedAfterSaving() throws {
    let input = try Self.silentRecording()
    let config = ModelConfiguration(isStoredInMemoryOnly: true)
    let container = try ModelContainer(for: LocalCard.self, configurations: config)
    let context = container.mainContext
    try LocalCard.save(
      CardDraft(word: "test", recording: input), finishing: true, replacing: nil, in: context)
    let card = try #require(try context.fetch(FetchDescriptor<LocalCard>()).first)
    let data = try #require(card.recording)
    #expect(SentenceAudio.duration(data) >= 0.9)
    let audio = SentenceAudio()
    try audio.play(data)
    #expect(audio.player?.isPlaying == true)
    audio.stopPlaying()
    #expect(audio.player == nil)
  }
}
