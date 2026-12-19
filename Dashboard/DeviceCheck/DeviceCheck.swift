import XCTest
final class DeviceCheck: XCTestCase {
  @MainActor func testSingleStagedMessage() throws {
    let app = XCUIApplication(bundleIdentifier: "in.sidekick.voicehack")
    guard app.state == .runningForeground else { throw XCTSkip("Stage unavailable") }
    let expected = "SIDEKICK AUTOMATION TEST. No emergency. Sample landmark: metro gate 2. Test map attached. No action needed."
    let text = app.descendants(matching:.any).matching(NSPredicate(format:"label CONTAINS %@ OR value CONTAINS %@",expected,expected)).firstMatch
    let button = app.buttons.matching(NSPredicate(format:"label ==[c] 'Send' OR identifier == 'sendButton' OR label ==[c] 'Send Message' OR label ==[c] 'Send iMessage'"))
    guard text.waitForExistence(timeout:3), button.count == 1, button.element.isHittable, button.element.isEnabled else {
      print("No tap. Exact body visible:", text.exists, "matching controls:",button.count)
      for b in app.buttons.allElementsBoundByIndex where b.label.lowercased().contains("send") {
        print("Candidate Send label:",b.label.prefix(18),"enabled:",b.isEnabled)
      }
      throw XCTSkip("No verified draft. No tap.")
    }
    button.element.tap()
    print("One staged send tapped")
  }
}
