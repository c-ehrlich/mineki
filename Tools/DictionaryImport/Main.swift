import Deinflection
import Dictionaries
import Foundation
import MinekiCore

@main
struct DictionaryImport {
  static func main() async {
    var arguments = Array(CommandLine.arguments.dropFirst())
    if arguments.first == "--lookup" {
      await lookup(Array(arguments.dropFirst()))
      return
    }
    if arguments.first == "--candidates" {
      await candidates(Array(arguments.dropFirst()))
      return
    }
    guard !arguments.isEmpty else {
      print(
        """
        Usage: dictionary-import <destination-directory> [--language th|ja|en] <archive.zip>...

        The destination is normally the app's Application Support/Dictionaries
        folder. Every archive is imported with its own language inferred unless
        --language is supplied.
        """)
      exit(64)
    }

    let destination = URL(fileURLWithPath: arguments.removeFirst(), isDirectory: true)
    var language: LanguageTag?
    if let flag = arguments.firstIndex(of: "--language"), arguments.count > flag + 1 {
      let value = arguments[flag + 1]
      arguments.removeSubrange(flag...(flag + 1))
      language = LanguageTag(rawValue: value)
    }
    guard !arguments.isEmpty else {
      print("No archives supplied.")
      exit(64)
    }

    do {
      let store = try DictionaryStore(directory: destination)
      for path in arguments {
        let url = URL(fileURLWithPath: path)
        print("Importing \(url.lastPathComponent)…")
        let dictionary = try await store.importArchive(
          at: url, language: language,
          progress: { fraction in
            print("  \(Int(fraction * 100))%")
          })
        print(
          "  \(dictionary.title) [\(dictionary.language.rawValue), \(dictionary.kind.rawValue)] "
            + "\(dictionary.termCount) terms → \(dictionary.id).sqlite")
      }
      for dictionary in try await store.installed() {
        print(
          "\(dictionary.language.rawValue)\t\(dictionary.kind.rawValue)\t"
            + "\(dictionary.termCount)\t\(dictionary.title)")
      }
    } catch {
      print("Import failed: \(error.localizedDescription)")
      exit(1)
    }
  }

  private static func candidates(_ arguments: [String]) async {
    guard let text = arguments.first else {
      print("Usage: dictionary-import --candidates <word>")
      exit(64)
    }
    do {
      let deinflector = try JapaneseDeinflector()
      for candidate in deinflector.candidates(for: text) {
        print(
          "\(candidate.text)\t[\(candidate.tag ?? "-")]\tsteps=\(candidate.steps.count)\t"
            + candidate.steps.joined(separator: " > "))
      }
    } catch {
      print("Deinflection failed: \(error.localizedDescription)")
      exit(1)
    }
  }

  private static func lookup(_ arguments: [String]) async {
    guard arguments.count >= 3 else {
      print("Usage: dictionary-import --lookup <directory> <th|ja|en> <word>")
      exit(64)
    }
    let directory = URL(fileURLWithPath: arguments[0], isDirectory: true)
    let language = LanguageTag(rawValue: arguments[1])
    let text = arguments.dropFirst(2).joined(separator: " ")
    do {
      let store = try DictionaryStore(directory: directory)
      let installed = try await store.installed()
      let ids =
        installed
        .filter { $0.language == language && $0.kind != .pitch }
        .map(\.id)
      let profile = LanguageProfile(language: language, dictionaryIDs: ids)
      let entries = try await store.lookup(text, in: profile)
      for entry in entries {
        print("\(entry.word.expression) [\(entry.word.reading ?? "-")]")
        for definition in entry.definitions {
          print(
            "  \(definition.dictionary): \(definition.text.replacingOccurrences(of: "\n", with: " / "))"
          )
        }
      }
      if entries.isEmpty { print("No match.") }
    } catch {
      print("Lookup failed: \(error.localizedDescription)")
      exit(1)
    }
  }
}
