import Dictionaries
import SwiftUI

/// Use TextKit's original UTF-16 positions for both single taps and native selections.
struct SentenceReader: UIViewRepresentable {
  let text: String
  let highlights: [NSRange]
  @Binding var target: LookupTarget?

  func makeCoordinator() -> Coordinator { Coordinator(target: $target) }

  func makeUIView(context: Context) -> UITextView {
    let view = UITextView(usingTextLayoutManager: false)
    view.isEditable = false
    view.backgroundColor = .clear
    view.font = .preferredFont(forTextStyle: .body)
    view.adjustsFontForContentSizeCategory = true
    view.text = text
    view.delegate = context.coordinator
    let tap = UITapGestureRecognizer(
      target: context.coordinator, action: #selector(Coordinator.tap(_:)))
    tap.cancelsTouchesInView = false
    view.addGestureRecognizer(tap)
    return view
  }

  func updateUIView(_ view: UITextView, context: Context) {
    if view.text != text { view.text = text }
    if target == nil && view.selectedRange.length > 0 {
      view.selectedRange = NSRange(location: 0, length: 0)
    }
    let storage = view.textStorage
    storage.beginEditing()
    storage.removeAttribute(.backgroundColor, range: NSRange(location: 0, length: storage.length))
    for range in highlights where NSMaxRange(range) <= storage.length {
      storage.addAttribute(
        .backgroundColor, value: UIColor.systemYellow.withAlphaComponent(0.4),
        range: range)
    }
    storage.endEditing()
  }

  final class Coordinator: NSObject, UITextViewDelegate {
    let target: Binding<LookupTarget?>
    init(target: Binding<LookupTarget?>) { self.target = target }

    func textViewDidChangeSelection(_ view: UITextView) {
      if view.selectedRange.length > 0 { target.wrappedValue = .selection(view.selectedRange) }
    }

    @objc func tap(_ gesture: UITapGestureRecognizer) {
      guard let view = gesture.view as? UITextView else { return }
      var point = gesture.location(in: view)
      point.x -= view.textContainerInset.left
      point.y -= view.textContainerInset.top
      let layout = view.layoutManager
      let glyph = layout.glyphIndex(for: point, in: view.textContainer)
      guard glyph < layout.numberOfGlyphs,
        layout.boundingRect(
          forGlyphRange: NSRange(location: glyph, length: 1),
          in: view.textContainer
        ).contains(point)
      else { return }
      target.wrappedValue = .tap(layout.characterIndexForGlyph(at: glyph))
    }
  }
}
