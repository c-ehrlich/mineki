import SwiftUI

#if canImport(ImagePlayground)
  import ImagePlayground
#endif

extension CardDraft {
  var imagePrompt: String? {
    let text = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return nil }
    // Image Playground supports fewer languages than the sentence editor.
    if language != .english,
      let english = translation?.trimmingCharacters(in: .whitespacesAndNewlines),
      !english.isEmpty
    {
      return english
    }
    return text
  }
}

enum SentenceImageStyle: String {
  case realistic = "Realistic"
  case cartoon = "Cartoon"
  case illustration = "Illustration"
  case sketch = "Sketch"

  static var choices: [Self] {
    #if compiler(>=6.1)
      if #available(iOS 27, *) { return [.realistic, .cartoon, .illustration, .sketch] }
      if #available(iOS 18.4, *) { return [.cartoon, .illustration, .sketch] }
    #endif
    return []
  }

  var symbol: String {
    switch self {
    case .realistic: "camera"
    case .cartoon: "face.smiling"
    case .illustration: "paintpalette"
    case .sketch: "pencil"
    }
  }

  func prompt(for sentence: String) -> String {
    // Any Style infers the rendering style from the description.
    self == .realistic ? "Create a photorealistic image. " + sentence : sentence
  }

  #if compiler(>=6.1) && canImport(ImagePlayground)
    @available(iOS 18.4, *)
    var preset: ImagePlaygroundStyle? {
      switch self {
      case .cartoon: return .animation
      case .illustration: return .illustration
      case .sketch: return .sketch
      case .realistic:
        #if compiler(>=6.4)
          if #available(iOS 27, *) { return .any }
        #endif
        return nil
      }
    }
  #endif
}

extension View {
  @ViewBuilder
  func sentenceImageStyle(_ style: SentenceImageStyle) -> some View {
    #if compiler(>=6.1) && canImport(ImagePlayground)
      if #available(iOS 18.4, *), let preset = style.preset {
        imagePlaygroundGenerationStyle(preset)
      } else {
        self
      }
    #else
      self
    #endif
  }
}
