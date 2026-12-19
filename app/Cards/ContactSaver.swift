// Puts a scanned card into the iPhone's own Contacts.

import Contacts
import Foundation
import JarvisCore

enum ContactSaver {
  /// Saves the card as a new contact and returns the sentence to show.
  static func save(_ fields: CardFields) async -> String {
    let store = CNContactStore()
    do {
      guard try await store.requestAccess(for: .contacts) else {
        return "Allow Contacts for Jarvis in Settings, then try again."
      }
    } catch {
      return "Allow Contacts for Jarvis in Settings, then try again."
    }

    let contact = CNMutableContact()
    if let name = fields.name {
      let words = name.split(separator: " ").map(String.init)
      contact.givenName = words.first ?? name
      contact.familyName = words.dropFirst().joined(separator: " ")
    }
    contact.organizationName = fields.company ?? ""
    contact.jobTitle = fields.title ?? ""
    contact.phoneNumbers = fields.phones.map {
      CNLabeledValue(label: CNLabelPhoneNumberMobile, value: CNPhoneNumber(stringValue: $0))
    }
    contact.emailAddresses = fields.emails.map {
      CNLabeledValue(label: CNLabelWork, value: $0 as NSString)
    }
    if let site = fields.website {
      contact.urlAddresses = [CNLabeledValue(label: CNLabelWork, value: site as NSString)]
    }
    if let place = fields.address {
      let address = CNMutablePostalAddress()
      address.street = place
      contact.postalAddresses = [CNLabeledValue(label: CNLabelWork, value: address)]
    }

    let request = CNSaveRequest()
    request.add(contact, toContainerWithIdentifier: nil)
    do {
      try store.execute(request)
      return "Saved to your iPhone contacts."
    } catch {
      return "Contacts would not save it: \(error.localizedDescription)"
    }
  }
}
