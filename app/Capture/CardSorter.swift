// Business cards: phones, emails and links come from the data detector; the
// on-device model only says which recognised line is the name, the company
// and the job title. An answer that is not one of the lines is thrown away.

import Foundation
import FoundationModels
import JarvisCore

@Generable
struct CardLineRoles {
  @Guide(description: "The person's full name, copied exactly from one of the lines. Empty when no line is a person's name.")
  var name: String

  @Guide(description: "The company or firm name, copied exactly from one of the lines. Empty when there is none.")
  var company: String

  @Guide(description: "The person's job title or role, copied exactly from one of the lines. Empty when there is none.")
  var jobTitle: String
}

enum CardSorter {
  static var isModelAvailable: Bool {
    if case .available = SystemLanguageModel.default.availability { return true }
    return false
  }

  /// The card's fields from its recognised lines, top to bottom, tidied for showing.
  static func fields(from lines: [String]) async -> CardFields {
    await sorted(from: lines).tidied(lines: lines)
  }

  private static func sorted(from lines: [String]) async -> CardFields {
    let found = CardContactDetector.find(in: lines.joined(separator: "\n"))
    let ruled = CardFields.fromLines(lines, phones: found.phones, emails: found.emails, urls: found.urls)
    guard isModelAvailable, !lines.isEmpty else { return ruled }

    // Only lines that are not a phone, email or link are offered to the model.
    let offered = lines.filter { line in
      !found.phones.contains { line.contains($0) }
        && !found.emails.contains { line.localizedCaseInsensitiveContains($0) }
        && !found.urls.contains { line.localizedCaseInsensitiveContains($0) }
        && !(ruled.address?.contains(line.trimmingCharacters(in: CharacterSet(charactersIn: ", "))) ?? false)
    }
    guard !offered.isEmpty else { return ruled }

    let session = LanguageModelSession(
      instructions: """
        You read the text lines of one business card.
        Say which line is the person's name, which is the company and which is the job title.
        Copy each answer exactly as one whole line from the list. Never join, shorten or change lines.
        Use an empty answer when no line fits.
        """
    )
    let prompt = "Lines:\n" + offered.joined(separator: "\n")
    let roles: CardLineRoles
    do {
      roles = try await session.respond(to: prompt, generating: CardLineRoles.self).content
    } catch {
      return ruled
    }

    var used: Set<String> = []
    func checked(_ answer: String) -> String? {
      guard let line = CardFields.pick(answer, from: offered), !used.contains(line) else { return nil }
      used.insert(line)
      return line
    }
    let name = checked(roles.name)
    let company = checked(roles.company)
    let title = checked(roles.jobTitle)

    // Where the model gave nothing usable, keep the rule's reading if that line is still free.
    func fallback(_ line: String?) -> String? {
      guard let line, !used.contains(line) else { return nil }
      used.insert(line)
      return line
    }
    return CardFields(
      name: name ?? fallback(ruled.name),
      company: company ?? fallback(ruled.company),
      title: title ?? fallback(ruled.title),
      phones: found.phones,
      emails: found.emails,
      website: found.urls.first,
      address: ruled.address)
  }
}

/// Phone numbers, email addresses and web links found by NSDataDetector.
enum CardContactDetector {
  static func find(in text: String) -> (phones: [String], emails: [String], urls: [String]) {
    let types = NSTextCheckingResult.CheckingType.phoneNumber.rawValue | NSTextCheckingResult.CheckingType.link.rawValue
    guard let detector = try? NSDataDetector(types: types) else { return ([], [], []) }
    let whole = NSRange(text.startIndex..., in: text)
    var phones: [String] = []
    var emails: [String] = []
    var urls: [String] = []
    for match in detector.matches(in: text, options: [], range: whole) {
      guard let range = Range(match.range, in: text) else { continue }
      let found = String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
      if match.resultType == .phoneNumber {
        let number = match.phoneNumber ?? found
        if !phones.contains(number) { phones.append(number) }
      } else if match.resultType == .link, let url = match.url {
        if url.scheme?.lowercased() == "mailto" {
          let address = found.lowercased().hasPrefix("mailto:") ? String(found.dropFirst("mailto:".count)) : found
          if !emails.contains(address) { emails.append(address) }
        } else if !urls.contains(found) {
          urls.append(found)
        }
      }
    }
    return (phones, emails, urls)
  }
}
