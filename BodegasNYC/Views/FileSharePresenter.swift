import SwiftUI
import UIKit

/// Something the system share sheet hands on as files: a walk history
/// export's files (#180), a recap video (#221).
protocol FileShareItem: Equatable {
    var activityItems: [Any] { get }
}

extension WalkHistoryTransfer.Export: FileShareItem {
    var activityItems: [Any] { files }
}

/// Presents the system share sheet with an item's files while `item` is
/// set, from a zero-size controller: `ShareSheetPresenter`'s pattern, for
/// file URLs (#180; generalised for #221's video, eng E11; Share a Walk's
/// picture keeps its own presenter for its link metadata). It presents from
/// the window's frontmost controller, so a sheet opened meanwhile does not
/// swallow it. `onFinish` gets the item and whether a destination
/// completed, once, when the sheet closes. Setting `item` to `nil` while
/// the sheet is up closes it, as a cancel (#221 DS5: Clear History).
struct FileSharePresenter<Item: FileShareItem>: UIViewControllerRepresentable {
    @Binding var item: Item?
    let onFinish: (Item, Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIViewController(context: Context) -> UIViewController {
        UIViewController()
    }

    func updateUIViewController(_ host: UIViewController, context: Context) {
        let coordinator = context.coordinator
        coordinator.finish = { shared, completed in
            if item == shared { item = nil }
            onFinish(shared, completed)
        }
        guard let item else {
            coordinator.closeIfPresented()
            return
        }
        guard coordinator.presented == nil else { return }
        guard let presenter = Self.frontmost(from: host) else {
            Task { @MainActor in coordinator.finish(item, false) }
            return
        }
        coordinator.presented = item
        let controller = UIActivityViewController(activityItems: item.activityItems, applicationActivities: nil)
        controller.popoverPresentationController?.sourceView = host.view
        controller.completionWithItemsHandler = { _, completed, _, _ in
            Task { @MainActor in coordinator.didFinish(completed: completed) }
        }
        coordinator.controller = controller
        presenter.present(controller, animated: true)
    }

    /// The controller to present from: the top of the host window's
    /// presentation chain, or `nil` when the host is not in a window.
    private static func frontmost(from host: UIViewController) -> UIViewController? {
        guard var top = host.view.window?.rootViewController else { return nil }
        while let presented = top.presentedViewController, !presented.isBeingDismissed {
            top = presented
        }
        return top
    }

    final class Coordinator {
        var presented: Item?
        weak var controller: UIViewController?
        var finish: (Item, Bool) -> Void = { _, _ in }

        func didFinish(completed: Bool) {
            guard let presented else { return }
            self.presented = nil
            controller = nil
            finish(presented, completed)
        }

        /// The item went away while the sheet is up: close it, as a cancel.
        func closeIfPresented() {
            guard presented != nil else { return }
            controller?.dismiss(animated: true)
            // Not inside SwiftUI's update pass, which must not change state.
            Task { @MainActor in self.didFinish(completed: false) }
        }
    }
}
