import Foundation

/// The copies that were read and wait to be saved: a picture until its size is found out, and those after it, so they
/// stay in their order.
///
/// Finding out a size can take a process of its own, and up to three seconds. Meanwhile others can be read, and the
/// user can change what may be saved: whoever saves them asks again then.
@MainActor
final class WaitingCopies {
    private let helper: PictureHelper
    /// The last of them, and how many there are.
    private var last: Task<Void, Never>?
    private var count = 0
    /// The sizes that are being found out.
    private var sizes: Set<Task<CGSize?, Never>> = []
    /// Whether nobody waits for a size any more.
    private var isHurried = false

    init(helper: PictureHelper) { self.helper = helper }

    /// Runs `save` with the size of `copied`, if it is a picture that has one, once those before are saved. When there
    /// is nothing to wait for, that is done when this returns. `save` also gets whether it waited.
    func add(_ copied: Copied, _ save: @escaping @MainActor (CGSize?, Bool) async -> Void) async {
        let size = copied.kind == .image ? copied.forms.first.map { measure($0.data) } : nil
        guard size != nil || count > 0 else { return await save(nil, false) }
        count += 1
        last = Task { [before = last] in
            await before?.value
            let found = await size?.value
            if let size { sizes.remove(size) }
            await save(found, true)
            count -= 1
        }
    }

    private func measure(_ data: Data) -> Task<CGSize?, Never> {
        let task = Task { [helper] in await helper.size(of: data) }
        sizes.insert(task)
        if isHurried { task.cancel() }
        return task
    }

    /// From now on pictures are saved without a size when that isn't known yet.
    func hurry() {
        isHurried = true
        for task in sizes { task.cancel() }
    }

    /// Returns when all that wait now are saved.
    func finish() async { await last?.value }
}
