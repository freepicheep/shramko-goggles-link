import Foundation
import GogglesAnalog
import Testing
@testable import GogglesLink

@MainActor
@Suite("AnalogModel")
struct AnalogModelTests {
    @Test func consentRequiredBeforeRiskActions() {
        let model = AnalogModel.preview
        #expect(model.pendingConsentAction == nil)

        model.perform("install")
        #expect(model.pendingConsentAction == "install")
        #expect(!model.consentChecked)

        // Confirming before checking the box is a no-op.
        model.confirmPendingAction()
        #expect(model.pendingConsentAction == "install")

        model.dismissConsent()
        #expect(model.pendingConsentAction == nil)
        #expect(!model.consentChecked)
    }

    @Test func bootSwitchAsksConsentWhenOff() {
        let model = AnalogModel.preview
        #expect(!model.bootIsOnAtPowerOn)
        model.perform("boot_switch")
        #expect(model.pendingConsentAction == "boot_on")
        model.dismissConsent()
        #expect(model.pendingConsentAction == nil)
    }
}
