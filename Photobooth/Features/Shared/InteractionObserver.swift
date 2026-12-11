import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Reports every touch in the window (and text typed into any field) as activity, for the idle
/// timers, without taking part in gesture handling.
///
/// It replaces a whole-screen `simultaneousGesture(DragGesture(minimumDistance: 0))`, which joins
/// gesture arbitration with every button underneath it and could cost a tap. This recogniser is
/// attached to the window, never delays or cancels touches, recognises alongside everything, and
/// fails on the first touch, so it can never win, block or swallow a tap.
struct InteractionObserver: UIViewRepresentable {
    let onActivity: () -> Void

    func makeUIView(context: Context) -> ObserverView {
        let view = ObserverView()
        view.onActivity = onActivity
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: ObserverView, context: Context) {
        view.onActivity = onActivity
    }

    static func dismantleUIView(_ view: ObserverView, coordinator: ()) {
        view.detach()
    }

    /// Installs the recogniser on whichever window it is placed in.
    final class ObserverView: UIView {
        var onActivity: () -> Void = {}
        private lazy var recognizer = PassiveTouchRecognizer { [weak self] in self?.onActivity() }
        private var textObservers: [NSObjectProtocol] = []

        override func didMoveToWindow() {
            super.didMoveToWindow()
            detach()
            guard let window else { return }
            window.addGestureRecognizer(recognizer)
            let center = NotificationCenter.default
            textObservers = [UITextField.textDidChangeNotification, UITextView.textDidChangeNotification].map { name in
                center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.onActivity() }
            }
        }

        func detach() {
            recognizer.view?.removeGestureRecognizer(recognizer)
            textObservers.forEach(NotificationCenter.default.removeObserver)
            textObservers = []
        }
    }
}

/// Calls `onTouch` when a touch begins, then fails immediately so it never interferes.
final class PassiveTouchRecognizer: UIGestureRecognizer, UIGestureRecognizerDelegate {
    private let onTouch: () -> Void

    init(onTouch: @escaping () -> Void) {
        self.onTouch = onTouch
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        delegate = self
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        onTouch()
        state = .failed
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }
}

extension View {
    /// Counts every touch and keystroke in the window as activity (see `InteractionObserver`).
    func observesInteraction(_ onActivity: @escaping () -> Void) -> some View {
        background(InteractionObserver(onActivity: onActivity).accessibilityHidden(true))
    }
}
