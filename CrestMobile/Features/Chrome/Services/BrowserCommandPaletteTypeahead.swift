import GameController
import SwiftUI
import UIKit

/// What a person types on a hardware keyboard into a window while a new
/// tab's palette is on its way, from the shortcut or button that opens it
/// until its field takes the keyboard. The field needs a moment to appear,
/// and keys typed meanwhile would reach nothing; the first time a field
/// takes the keyboard after launch, the system drops them even once it has.
/// A hidden view in the window reads the keys themselves instead, and the
/// palette's field gets what they typed once it has the keyboard, ahead of
/// anything typed since, then Return when one was pressed. What is held for
/// a palette that never takes the keyboard goes nowhere, as it would have.
///
/// Keys the system still sends to a field that is giving up the keyboard, as
/// one that had it when the new palette was asked for, are held too.
///
/// Crest's own shortcuts still run as they are pressed: the hidden view sits
/// in the window's responder chain, and keys pressed with Command or Control
/// pass on.
@MainActor
final class BrowserCommandPaletteTypeahead {
    // MARK: - Static Variables

    /// How long keys wait for a field that never takes the keyboard.
    private static let patience: Duration = .seconds(1)
    /// The keys the window whose palette is on its way holds. Keys reach one
    /// window at a time, so one window holds them at a time.
    private static var holding: BrowserCommandPaletteTypeahead?

    // MARK: - Types

    /// What the person typed before the palette's field had the keyboard.
    struct Typed {
        /// The text typed, in order.
        let text: String
        /// Whether Return followed the text.
        let returns: Bool
    }

    /// The window a browser's new-tab palettes open in, which holds the keys
    /// typed for them. Each window of the app can be key in its own scene,
    /// so the browser that asks for a palette names its own.
    @MainActor
    final class Anchor {
        /// A view in the window, which `Marker` puts there.
        fileprivate weak var view: UIView?
    }

    /// Puts an anchor in the window this view is shown in.
    struct Marker: UIViewRepresentable {
        let anchor: Anchor

        func makeUIView(context: Context) -> UIView {
            let view = UIView()
            view.isUserInteractionEnabled = false
            view.isAccessibilityElement = false
            anchor.view = view
            return view
        }

        func updateUIView(_ uiView: UIView, context: Context) {
            anchor.view = uiView
        }
    }

    /// The view that takes the keys: off screen, and out of reach of touch
    /// and of what reads the screen aloud.
    private final class Catcher: UIView {
        weak var typeahead: BrowserCommandPaletteTypeahead?
        /// The presses this view took as they began, whose other phases it
        /// takes too.
        private var taken: Set<UIPress> = []

        init() {
            super.init(frame: CGRect(x: -100, y: -100, width: 1, height: 1))
            isUserInteractionEnabled = false
            isAccessibilityElement = false
            accessibilityElementsHidden = true
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override var canBecomeFirstResponder: Bool { true }

        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            let took = typeahead?.take(presses) ?? []
            taken.formUnion(took)
            let passed = presses.subtracting(took)
            if !passed.isEmpty { super.pressesBegan(passed, with: event) }
        }

        override func pressesChanged(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            let passed = presses.subtracting(taken)
            if !passed.isEmpty { super.pressesChanged(passed, with: event) }
        }

        override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            let passed = presses.subtracting(taken)
            taken.subtract(presses)
            if !passed.isEmpty { super.pressesEnded(passed, with: event) }
        }

        override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            let passed = presses.subtracting(taken)
            taken.subtract(presses)
            if !passed.isEmpty { super.pressesCancelled(passed, with: event) }
        }
    }

    // MARK: - Variables

    private let catcher = Catcher()
    /// The text typed so far, with Delete taking back the last character.
    private var text = ""
    /// Whether the person pressed Return; nothing typed after it is held.
    private var returns = false
    private var patienceTask: Task<Void, Never>?

    // MARK: - Initializers

    private init(host: UIView) {
        catcher.typeahead = self
        host.addSubview(catcher)
    }

    // MARK: - Actions

    /// Starts the system's watch for hardware keyboards, which reports one
    /// only a moment after the app first asks.
    static func watchForKeyboards() {
        _ = GCKeyboard.coalesced
    }

    /// Holds what is typed into `anchor`'s window from now on, as a new tab's
    /// palette opens there, keeping what it already holds. Without a
    /// hardware keyboard nothing can be typed before the field has the
    /// keyboard, so nothing is held.
    static func hold(in anchor: Anchor) {
        guard GCKeyboard.coalesced != nil, let window = anchor.view?.window,
            let host = window.rootViewController?.view
        else { return }
        if let holding, holding.catcher.window === window {
            if !holding.catcher.isFirstResponder { holding.catcher.becomeFirstResponder() }
            holding.waitPatiently()
            return
        }
        release()
        let typeahead = BrowserCommandPaletteTypeahead(host: host)
        guard typeahead.catcher.becomeFirstResponder() else {
            typeahead.catcher.removeFromSuperview()
            return
        }
        holding = typeahead
        typeahead.waitPatiently()
    }

    /// What was typed into `window` for its palette's field, which has just
    /// taken the keyboard, or nil when nothing was held there. The keys stop
    /// being held.
    static func handOver(in window: UIWindow?) -> Typed? {
        guard let typeahead = holding, typeahead.catcher.window === window else { return nil }
        let typed = Typed(text: typeahead.text, returns: typeahead.returns)
        release()
        return typed
    }

    /// Takes the keys among `presses` that reach a field in `window` while the
    /// window holds keys, as reach one giving up the keyboard to the hidden
    /// view, and answers those it took.
    static func take(_ presses: Set<UIPress>, in window: UIWindow?) -> Set<UIPress> {
        guard let window, let typeahead = holding, typeahead.catcher.window === window else { return [] }
        return typeahead.take(presses)
    }

    /// Stops holding keys. What was held goes nowhere.
    static func release() {
        guard let typeahead = holding else { return }
        holding = nil
        typeahead.patienceTask?.cancel()
        // Leaving the window gives up the keyboard if the hidden view has it.
        typeahead.catcher.removeFromSuperview()
    }

    /// Lets go of the keys if nothing takes them in time.
    private func waitPatiently() {
        patienceTask?.cancel()
        patienceTask = Task { [weak self] in
            try? await Task.sleep(for: Self.patience)
            guard !Task.isCancelled, let self, Self.holding === self else { return }
            Self.release()
        }
    }

    // MARK: - Actions - Keys

    /// Takes the keys among `presses` this window holds, and answers them.
    private func take(_ presses: Set<UIPress>) -> Set<UIPress> {
        presses.filter { press in press.key.map(take) ?? false }
    }

    /// Takes a key pressed while the palette is on its way: text, Delete and
    /// Return, and anything after Return. Keys pressed with Command or
    /// Control, and keys that type nothing, such as arrows, Tab and Escape,
    /// pass on.
    private func take(_ key: UIKey) -> Bool {
        if returns { return true }
        guard key.modifierFlags.isDisjoint(with: [.command, .control]) else { return false }
        switch key.keyCode {
        case .keyboardReturnOrEnter, .keypadEnter:
            guard key.modifierFlags.isDisjoint(with: [.shift, .alternate]) else { return false }
            returns = true
            return true
        case .keyboardDeleteOrBackspace:
            if !text.isEmpty { text.removeLast() }
            return true
        default:
            let typed = key.characters
            guard !typed.isEmpty, typed.unicodeScalars.allSatisfy(Self.types) else { return false }
            text += typed
            return true
        }
    }

    /// Whether a key's character types text, rather than controlling or
    /// moving, as Tab, Escape and the arrow and function keys do.
    private static func types(_ scalar: Unicode.Scalar) -> Bool {
        !CharacterSet.controlCharacters.contains(scalar) && !(0xF700...0xF8FF).contains(scalar.value)
    }
}
