import Observation

extension ObservationRegistrar {
    /// Makes a change and tells of it after that, for the `withMutation` of a class that views are drawn from.
    ///
    /// Observation tells before the new value is there. SwiftUI mostly draws later, but when a scroll still waits, as
    /// after an arrow key, it does that right while it is told, and draws the views along with it. They would see the
    /// old value, and nothing would tell them of the new one: a dialog was open that nobody saw.
    ///
    /// Only what is assigned comes by here. A change in place, such as `append` or `list[0] = …`, is told before it is
    /// made, so these classes assign the whole value. SwiftLint checks that by the names of their properties: a new one
    /// goes into the rule `clipboard_change_in_place` too.
    func store<Subject: Observable, Member, Result>(
        _ change: () throws -> Result, thenTellOf keyPath: KeyPath<Subject, Member>, in subject: Subject
    ) rethrows -> Result {
        let result = try change()
        withMutation(of: subject, keyPath: keyPath) {}
        return result
    }
}
