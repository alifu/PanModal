//
//  PanModalPresentationTests.swift
//  PanModalTests
//
//  Checks that the presented sheet is actually visible after presentation:
//  it has a real size and its rounded-corner mask covers it.
//
//  Background: on iOS 27 UIKit can read `presentedView` before the container view
//  exists, so the sheet used to be created at zero size and its mask was built
//  from that zero rect, which clipped the whole sheet away (only the dimmed
//  background was visible).
//

import XCTest
@testable import PanModal

// MARK: - Test doubles

/**
 A presentable whose layout is configurable, so the same checks run against
 several height configurations.
 */
private final class ConfigurablePresentable: UIViewController, PanModalPresentable {

    enum Configuration {
        case maxHeight
        case contentHeight
        case intrinsicHeight
        case scrollable
        /// A short-form height that would put the sheet below the bottom of the screen.
        case degenerateShortForm
    }

    private let configuration: Configuration
    private let tableView = UITableView(frame: .zero, style: .plain)

    init(configuration: Configuration) {
        self.configuration = configuration
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .white
        guard configuration == .scrollable else { return }
        tableView.frame = view.bounds
        tableView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(tableView)
    }

    var panScrollable: UIScrollView? {
        return configuration == .scrollable ? tableView : nil
    }

    var shortFormHeight: PanModalHeight {
        switch configuration {
        case .maxHeight: return .maxHeight
        case .contentHeight: return .contentHeight(300)
        case .intrinsicHeight: return .intrinsicHeight
        case .scrollable: return .contentHeight(300)
        case .degenerateShortForm: return .contentHeight(-500)
        }
    }

    var longFormHeight: PanModalHeight {
        return .maxHeightWithTopInset(50)
    }

    /// Matches what the library returns for a panModal-presented controller.
    /// Forced on because the early-access delegate below is not a `PanModalPresentationDelegate`.
    var shouldRoundTopCorners: Bool { return true }
    var showDragIndicator: Bool { return true }
    var isHapticFeedbackEnabled: Bool { return false }
}

/**
 Vends the real PanModal presentation objects, but reads `presentedView`
 straight after the presentation controller is created, before UIKit has
 set `containerView`. This is what UIKit does on iOS 27 and makes the bug
 reproducible on every run.
 */
private final class EarlyPresentedViewAccessDelegate: NSObject, UIViewControllerTransitioningDelegate {

    private let wrapped = PanModalPresentationDelegate.default

    func animationController(forPresented presented: UIViewController,
                             presenting: UIViewController,
                             source: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        return wrapped.animationController(forPresented: presented, presenting: presenting, source: source)
    }

    func animationController(forDismissed dismissed: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        return wrapped.animationController(forDismissed: dismissed)
    }

    func presentationController(forPresented presented: UIViewController,
                                presenting: UIViewController?,
                                source: UIViewController) -> UIPresentationController? {
        let controller = wrapped.presentationController(forPresented: presented, presenting: presenting, source: source)
        _ = controller?.presentedView // containerView is still nil here
        return controller
    }
}

// MARK: - Tests

final class PanModalPresentationTests: XCTestCase {

    private enum Constants {
        static let presentationTimeout: TimeInterval = 5
        static let sizeAccuracy: CGFloat = 0.5
    }

    private var presenter: UIViewController!
    private var earlyAccessDelegate: EarlyPresentedViewAccessDelegate?
    private var extraWindow: UIWindow?

    override func setUp() {
        super.setUp()
        continueAfterFailure = true
        presenter = hostRootViewController()
    }

    override func tearDown() {
        dismissPresentedViewController()
        removeExtraWindow()
        earlyAccessDelegate = nil
        presenter = nil
        super.tearDown()
    }

    // MARK: Early access to presentedView (iOS 27 ordering, deterministic)

    func testSheetIsVisibleWhenPresentedViewIsReadBeforeContainerExists_maxHeight() {
        assertSheetIsVisible(afterEarlyAccessPresenting: .maxHeight)
    }

    func testSheetIsVisibleWhenPresentedViewIsReadBeforeContainerExists_contentHeight() {
        assertSheetIsVisible(afterEarlyAccessPresenting: .contentHeight)
    }

    func testSheetIsVisibleWhenPresentedViewIsReadBeforeContainerExists_intrinsicHeight() {
        assertSheetIsVisible(afterEarlyAccessPresenting: .intrinsicHeight)
    }

    func testSheetIsVisibleWhenPresentedViewIsReadBeforeContainerExists_scrollable() {
        assertSheetIsVisible(afterEarlyAccessPresenting: .scrollable)
    }

    // MARK: Normal ordering (what iOS 18 does; intermittent failure on iOS 27)

    func testSheetIsVisibleAfterNormalPresentation_maxHeight() {
        assertSheetIsVisible(afterNormalPresenting: .maxHeight)
    }

    func testSheetIsVisibleAfterNormalPresentation_scrollable() {
        assertSheetIsVisible(afterNormalPresenting: .scrollable)
    }

    // MARK: Safe area

    func testLayoutOffsetsComeFromThePresentingWindowEvenWhenAnotherWindowIsKey() {
        guard let hostWindow = presenter.view.window else {
            return XCTFail("The host window is missing")
        }
        makeSmallWindowKey(in: hostWindow.windowScene)

        let presentable = ConfigurablePresentable(configuration: .maxHeight)
        present(presentable, using: { self.presenter.presentPanModal(presentable, completion: $0) })

        let expected = hostWindow.safeAreaInsets
        XCTAssertGreaterThan(expected.top, 0, "The simulator device should have a top safe area")
        XCTAssertEqual(presentable.topLayoutOffset, expected.top, accuracy: Constants.sizeAccuracy)
        XCTAssertEqual(presentable.bottomLayoutOffset, expected.bottom, accuracy: Constants.sizeAccuracy)
    }

    // MARK: Animator

    func testSheetStaysOnScreenWhenShortFormHeightIsDegenerate() {
        assertSheetIsVisible(afterNormalPresenting: .degenerateShortForm)
    }

    // MARK: - Scenarios

    private func assertSheetIsVisible(afterEarlyAccessPresenting configuration: ConfigurablePresentable.Configuration,
                                      file: StaticString = #file, line: UInt = #line) {
        let presentable = ConfigurablePresentable(configuration: configuration)
        let delegate = EarlyPresentedViewAccessDelegate()
        earlyAccessDelegate = delegate

        presentable.modalPresentationStyle = .custom
        presentable.transitioningDelegate = delegate

        present(presentable, using: { self.presenter.present(presentable, animated: true, completion: $0) })
        assertSheetIsVisible(presentable, file: file, line: line)
    }

    private func assertSheetIsVisible(afterNormalPresenting configuration: ConfigurablePresentable.Configuration,
                                      file: StaticString = #file, line: UInt = #line) {
        let presentable = ConfigurablePresentable(configuration: configuration)

        present(presentable, using: { self.presenter.presentPanModal(presentable, completion: $0) })
        assertSheetIsVisible(presentable, file: file, line: line)
    }

    // MARK: - Assertions

    private func assertSheetIsVisible(_ presentable: UIViewController,
                                      file: StaticString = #file, line: UInt = #line) {

        guard let controller = presentable.presentationController as? PanModalPresentationController,
              let container = controller.containerView else {
            return XCTFail("Expected a PanModalPresentationController with a container view", file: file, line: line)
        }
        let sheet = controller.presentedView

        // The sheet has a real size and sits on screen.
        XCTAssertEqual(sheet.bounds.width, container.bounds.width, accuracy: Constants.sizeAccuracy,
                       "Sheet is as wide as the container", file: file, line: line)
        XCTAssertGreaterThan(sheet.bounds.height, 0, "Sheet has a height", file: file, line: line)
        XCTAssertLessThan(sheet.frame.minY, container.bounds.height, "Sheet is not below the screen", file: file, line: line)

        // The mask is rasterized at the screen's scale, not a stale or default one.
        XCTAssertEqual(sheet.layer.rasterizationScale, container.traitCollection.displayScale,
                       "Rasterization scale matches the display", file: file, line: line)

        // The presented controller's view lives inside the sheet and is not collapsed.
        XCTAssertTrue(presentable.view.superview === sheet, "Presented view is inside the sheet", file: file, line: line)
        XCTAssertGreaterThan(presentable.view.bounds.width, 0, "Presented view has a width", file: file, line: line)

        // The rounded-corner mask covers the whole sheet, not just the drag-indicator notch.
        guard let mask = sheet.layer.mask as? CAShapeLayer, let path = mask.path else {
            return XCTFail("Expected a rounded-corner mask on the sheet", file: file, line: line)
        }
        let maskBounds = path.boundingBoxOfPath
        XCTAssertGreaterThanOrEqual(maskBounds.width, sheet.bounds.width - Constants.sizeAccuracy,
                                    "Mask is as wide as the sheet (was \(maskBounds))", file: file, line: line)
        XCTAssertGreaterThanOrEqual(maskBounds.height, sheet.bounds.height - Constants.sizeAccuracy,
                                    "Mask is as tall as the sheet (was \(maskBounds))", file: file, line: line)
    }

    // MARK: - Helpers

    private func hostRootViewController() -> UIViewController {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
        let window = windows.first(where: { $0.isKeyWindow }) ?? windows.first
        guard let root = window?.rootViewController else {
            preconditionFailure("The test host app has no root view controller")
        }
        return root
    }

    /// Runs `start`, which must call the given completion once presentation finishes.
    private func present(_ presentable: UIViewController,
                         using start: (@escaping () -> Void) -> Void,
                         file: StaticString = #file, line: UInt = #line) {
        let presented = expectation(description: "presentation finished")
        start { presented.fulfill() }
        wait(for: [presented], timeout: Constants.presentationTimeout)
    }

    /// A small window with no safe area, made key, like an alert or keyboard window can be.
    private func makeSmallWindowKey(in scene: UIWindowScene?) {
        guard let scene = scene else { return XCTFail("The host window has no scene") }
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 100, height: 100)
        window.rootViewController = UIViewController()
        window.makeKeyAndVisible()
        extraWindow = window
    }

    private func removeExtraWindow() {
        guard let window = extraWindow else { return }
        window.isHidden = true
        extraWindow = nil
        presenter?.view.window?.makeKeyAndVisible()
    }

    private func dismissPresentedViewController() {
        guard presenter?.presentedViewController != nil else { return }
        let dismissed = expectation(description: "dismissal finished")
        presenter.dismiss(animated: false) { dismissed.fulfill() }
        wait(for: [dismissed], timeout: Constants.presentationTimeout)
    }
}
