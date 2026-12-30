import SwiftUI
import ReadiumShared
import ReadiumNavigator

final class ReaderContainerViewController: UIViewController {
    let navigator: EPUBNavigatorViewController
    var onReadFromHere: ((Locator) -> Void)?

    init(navigator: EPUBNavigatorViewController) {
        self.navigator = navigator
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        addChild(navigator)
        navigator.view.frame = view.bounds
        navigator.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(navigator.view)
        navigator.didMove(toParent: self)
    }

    @objc func readFromHere(_ sender: Any?) {
        guard let selection = navigator.currentSelection else { return }
        navigator.clearSelection()
        onReadFromHere?(selection.locator)
    }
}

struct NavigatorWrapper: UIViewControllerRepresentable {
    let navigator: EPUBNavigatorViewController
    let onReadFromHere: (Locator) -> Void

    func makeUIViewController(context: Context) -> ReaderContainerViewController {
        let vc = ReaderContainerViewController(navigator: navigator)
        vc.onReadFromHere = onReadFromHere
        return vc
    }

    func updateUIViewController(_ vc: ReaderContainerViewController, context: Context) {}
}
