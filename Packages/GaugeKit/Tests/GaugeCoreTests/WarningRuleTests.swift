import Testing

@testable import GaugeCore

@Suite struct WarningRuleTests {
    @Test func aboveRuleIsInclusiveAndIgnoresMissingValues() {
        let rule = WarningRule(
            comparison: .above, range: 0.5...1, step: 0.05, defaultThreshold: 0.9,
            defaultEnabled: false)
        #expect(rule.isTriggered(value: 0.9, threshold: 0.9, enabled: true))
        #expect(!rule.isTriggered(value: 0.89, threshold: 0.9, enabled: true))
        #expect(!rule.isTriggered(value: 0.99, threshold: 0.9, enabled: false))
        #expect(!rule.isTriggered(value: nil, threshold: 0.9, enabled: true))
    }

    @Test func belowRuleIsInclusive() {
        let rule = WarningRule(
            comparison: .below, range: 0.05...0.5, step: 0.05, defaultThreshold: 0.2,
            defaultEnabled: true)
        #expect(rule.isTriggered(value: 0.2, threshold: 0.2, enabled: true))
        #expect(!rule.isTriggered(value: 0.21, threshold: 0.2, enabled: true))
    }

    @Test func thresholdIsClampedIntoRange() {
        let rule = WarningRule(
            comparison: .above, range: 0.5...1, step: 0.05, defaultThreshold: 0.9,
            defaultEnabled: false)
        #expect(rule.isTriggered(value: 0.5, threshold: 0.1, enabled: true))
        #expect(!rule.isTriggered(value: 0.99, threshold: 5, enabled: true))
    }

    @Test func onOffRuleTriggersAtOneOnly() {
        let rule = WarningRule.onOff(defaultEnabled: true)
        #expect(rule.isTriggered(value: 1, threshold: 1, enabled: true))
        #expect(!rule.isTriggered(value: 0, threshold: 1, enabled: true))
        #expect(!rule.isTriggered(value: nil, threshold: 1, enabled: true))
        #expect(rule.defaultEnabled)
        #expect(!WarningRule.onOff(defaultEnabled: false).defaultEnabled)
        #expect(!rule.hasAdjustableThreshold)
    }

    @Test func aboveRuleStaysOnUntilTheValueIsTheMarginBelow() {
        let rule = WarningRule(
            comparison: .above, range: 0.5...1, step: 0.05, defaultThreshold: 0.9, defaultEnabled: true, margin: 0.05)
        func isOn(_ value: Double?, was: Bool) -> Bool {
            rule.isTriggered(value: value, threshold: 0.9, enabled: true, wasTriggered: was)
        }
        #expect(isOn(0.89, was: true))
        #expect(isOn(0.86, was: true))
        // Exactly the margin below counts as clearly back, whatever 0.9 - 0.05 rounds to.
        #expect(!isOn(0.85, was: true))
        #expect(!isOn(0.5, was: true))
        // The margin never turns a warning on.
        #expect(!isOn(0.89, was: false))
        #expect(isOn(0.9, was: false))
        #expect(!isOn(nil, was: true))
        #expect(!isOn(.nan, was: true))
    }

    @Test func belowRuleStaysOnUntilTheValueIsTheMarginAbove() {
        let rule = WarningRule(
            comparison: .below, range: 0.05...0.5, step: 0.05, defaultThreshold: 0.2, defaultEnabled: true,
            margin: 0.02)
        func isOn(_ value: Double, was: Bool) -> Bool {
            rule.isTriggered(value: value, threshold: 0.2, enabled: true, wasTriggered: was)
        }
        #expect(isOn(0.2, was: false))
        #expect(isOn(0.21, was: true))
        #expect(!isOn(0.22, was: true))
        #expect(!isOn(0.21, was: false))
    }

    @Test func disabledRuleIsOffWhateverItWas() {
        let rule = WarningRule(
            comparison: .above, range: 0.5...1, step: 0.05, defaultThreshold: 0.9, defaultEnabled: true, margin: 0.05)
        #expect(!rule.isTriggered(value: 0.95, threshold: 0.9, enabled: false, wasTriggered: true))
    }

    /// An on/off rule has no margin: it is off as soon as the value says so.
    @Test func onOffRuleTurnsOffAtOnce() {
        let rule = WarningRule.onOff(defaultEnabled: true)
        #expect(rule.margin == 0)
        #expect(!rule.isTriggered(value: 0, threshold: 1, enabled: true, wasTriggered: true))
        #expect(rule.isTriggered(value: 1, threshold: 1, enabled: true, wasTriggered: true))
    }

    @Test func sliderRuleHasAdjustableThreshold() {
        let rule = WarningRule(
            comparison: .above, range: 0.5...1, step: 0.05, defaultThreshold: 0.9,
            defaultEnabled: false)
        #expect(rule.hasAdjustableThreshold)
    }
}
