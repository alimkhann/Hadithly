import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

private final class CurlAxisObserver: UIGestureRecognizer {
    private var start: CGPoint?
    private var decided = false
    var onVertical: (() -> Void)?
    var onEnd: (() -> Void)?

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first, touches.count == 1 else { state = .failed; return }
        start = touch.location(in: view)
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard !decided, let start, let touch = touches.first else { return }
        let point = touch.location(in: view)
        let dx = abs(point.x - start.x), dy = abs(point.y - start.y)
        guard max(dx, dy) >= 2 else { return }
        decided = true
        if dy > dx { onVertical?() }
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        onEnd?()
        state = .failed
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { onEnd?(); state = .failed }
    override func reset() { start = nil; decided = false }
}

#if DEBUG
struct NativeCurlProbe: View {
    @State private var page = 0

    var body: some View {
        NativeCurlPager(page: $page)
            .ignoresSafeArea()
            .overlay(alignment: .top) {
                Text("\(page)")
                    .accessibilityIdentifier("nativeCurl.page")
                    .padding(8)
                    .background(.regularMaterial, in: Capsule())
            }
    }
}

private struct NativeCurlPager: UIViewControllerRepresentable {
    @Binding var page: Int

    func makeCoordinator() -> Coordinator { Coordinator(page: $page) }

    func makeUIViewController(context: Context) -> UIPageViewController {
        let rightSpine = ProcessInfo.processInfo.environment["PAGING_SPINE_MAX"] == "1"
        let options: [UIPageViewController.OptionsKey: Any]? = rightSpine ? [.spineLocation: NSNumber(value: UIPageViewController.SpineLocation.max.rawValue)] : nil
        let controller = UIPageViewController(transitionStyle: .pageCurl, navigationOrientation: .horizontal, options: options)
        let doubleSided = ProcessInfo.processInfo.environment["PAGING_DOUBLE_SIDED"] == "1"
        controller.isDoubleSided = doubleSided
        controller.dataSource = context.coordinator
        controller.delegate = context.coordinator
        let pages = context.coordinator.pages
        controller.setViewControllers([doubleSided ? pages[rightSpine ? 4 : 1] : pages[0]], direction: .forward, animated: false)
        return controller
    }

    func updateUIViewController(_ controller: UIPageViewController, context: Context) {}

    final class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
        @Binding var page: Int
        let pages: [UIViewController]

        init(page: Binding<Int>) {
            _page = page
            if ProcessInfo.processInfo.environment["PAGING_DOUBLE_SIDED"] == "1" {
                let rightSpine = ProcessInfo.processInfo.environment["PAGING_SPINE_MAX"] == "1"
                pages = (0..<(rightSpine ? 6 : 7)).map { index in
                    let isBack = index.isMultiple(of: 2) != rightSpine
                    let host = UIHostingController(rootView: AnyView(
                        Group {
                            if isBack { Color.black.ignoresSafeArea() }
                            else { NativeCurlProbePage(index: rightSpine ? (4 - index) / 2 : index / 2) }
                        }
                    ))
                    host.view.backgroundColor = isBack ? .black : .systemBackground
                    return host
                }
            } else {
                pages = (0..<3).map { index in
                    let host = UIHostingController(rootView: NativeCurlProbePage(index: index))
                    host.view.backgroundColor = .systemBackground
                    return host
                }
            }
        }

        func pageViewController(_ pageViewController: UIPageViewController, viewControllerBefore viewController: UIViewController) -> UIViewController? {
            guard let index = pages.firstIndex(of: viewController), index > 0 else { return nil }
            return pages[index - 1]
        }

        func pageViewController(_ pageViewController: UIPageViewController, viewControllerAfter viewController: UIViewController) -> UIViewController? {
            guard let index = pages.firstIndex(of: viewController), index + 1 < pages.count else { return nil }
            return pages[index + 1]
        }

        func pageViewController(_ pageViewController: UIPageViewController, didFinishAnimating finished: Bool, previousViewControllers: [UIViewController], transitionCompleted completed: Bool) {
            guard completed else { return }
            if ProcessInfo.processInfo.environment["PAGING_DOUBLE_SIDED"] == "1" {
                let rightSpine = ProcessInfo.processInfo.environment["PAGING_SPINE_MAX"] == "1"
                guard let index = pageViewController.viewControllers?.compactMap({ pages.firstIndex(of: $0) }).first(where: { $0.isMultiple(of: 2) == rightSpine }) else { return }
                page = rightSpine ? (4 - index) / 2 : index / 2
            } else if let visible = pageViewController.viewControllers?.first, let index = pages.firstIndex(of: visible) {
                page = index
            }
        }
    }
}

private struct NativeCurlProbePage: View {
    let index: Int

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Page \(index + 1)").font(.largeTitle)
                ForEach(0..<18) { row in
                    Text("Page \(index + 1), passage \(row + 1). " + String(repeating: "A reader can scroll this passage before turning the page. ", count: 4))
                        .accessibilityIdentifier("nativeCurl.\(index).\(row)")
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 80)
        }
        .background(Color(uiColor: .systemBackground))
    }
}

#endif

struct NativeReaderTurn {
    let id: UUID
    let turn: ReaderPageTurn
    let destination: ReaderModel.RenderedPageContext
    let settle: (Bool) -> Bool
}

struct NativeReaderCurl: UIViewControllerRepresentable {
    let current: ReaderModel.RenderedPageContext
    let previous: ReaderModel.RenderedPageContext?
    let next: ReaderModel.RenderedPageContext?
    let direction: HorizontalDirection
    let navigationRevision: Int
    let enabled: Bool
    let backside: Color?
    let programmaticTurn: NativeReaderTurn?
    let content: (ReaderModel.RenderedPageContext) -> AnyView
    let onTransition: () -> Void
    let makeTurnWitness: () -> ReaderTurnWitness?
    let onUnpreparedTurn: (ReaderPageTurn, ReaderTurnWitness?) -> Void
    let commit: (ReaderModel.RenderedPageContext, Int, String, ReaderTurnWitness?) -> Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIViewController(context: Context) -> UIPageViewController {
        let rightSpine = backside != nil && direction == .rtl
        let options: [UIPageViewController.OptionsKey: Any]? = rightSpine ? [.spineLocation: NSNumber(value: UIPageViewController.SpineLocation.max.rawValue)] : nil
        let controller = UIPageViewController(transitionStyle: .pageCurl, navigationOrientation: .horizontal, options: options)
        controller.isDoubleSided = backside != nil
        controller.dataSource = context.coordinator
        controller.delegate = context.coordinator
        context.coordinator.update(self, controller: controller)
        return controller
    }

    func updateUIViewController(_ controller: UIPageViewController, context: Context) {
        context.coordinator.update(self, controller: controller)
    }

    final class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate, UIGestureRecognizerDelegate {
        private var parent: NativeReaderCurl?
        private var hosts: [String: UIHostingController<AnyView>] = [:]
        private var backHosts: [String: UIHostingController<AnyView>] = [:]
        private var transitioning = false
        private var lastProgrammaticTurn: UUID?
        private var pending:
            (
                page: ReaderModel.RenderedPageContext, revision: Int, originID: String, witness: ReaderTurnWitness?
            )?
        private var axisObserver: CurlAxisObserver?
        private var verticalTouch = false
        private var pagePans: [UIPanGestureRecognizer] = []
        private weak var controller: UIPageViewController?
        private var edgeTap: UITapGestureRecognizer?
        private var edgeTapWitness: ReaderTurnWitness?

        private func prioritizePageTurns(in view: UIView) {
            if let scroll = view as? UIScrollView {
                // The scroll pan otherwise wins diagonal corner turns before UIKit can start the curl.
                pagePans.forEach { scroll.panGestureRecognizer.require(toFail: $0) }
            }
            view.subviews.forEach { prioritizePageTurns(in: $0) }
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool { true }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard gestureRecognizer === edgeTap, let view = controller?.view else { return true }
            let point = touch.location(in: view)
            let acceptsTouch =
                parent?.enabled == true && !transitioning
                && point.y >= view.bounds.height * 0.15 && point.y <= view.bounds.height * 0.85
                && (point.x <= view.bounds.width * 0.12 || point.x >= view.bounds.width * 0.88)
            edgeTapWitness = acceptsTouch ? parent?.makeTurnWitness() : nil
            return acceptsTouch
        }

        @objc private func edgeTapped(_ gesture: UITapGestureRecognizer) {
            let witness = edgeTapWitness
            edgeTapWitness = nil
            guard let parent, parent.enabled, let controller, !transitioning else { return }
            let isLeft = gesture.location(in: controller.view).x < controller.view.bounds.midX
            let turn: ReaderPageTurn = (isLeft == (parent.direction == .ltr)) ? .previous : .next
            guard let destination = turn == .previous ? parent.previous : parent.next else {
                parent.onUnpreparedTurn(turn, witness)
                return
            }
            let revision = parent.navigationRevision
            let origin = parent.current.id
            animate(destination, turn: turn, in: controller) { [weak self] finished in
                finished && self?.parent?.commit(destination, revision, origin, witness) == true
            }
        }

        private func animate(
            _ destination: ReaderModel.RenderedPageContext, turn: ReaderPageTurn,
            in controller: UIPageViewController, settle: @escaping (Bool) -> Bool
        ) {
            guard let parent, !transitioning else {
                _ = settle(false)
                return
            }
            let goesLeft = (turn == .previous) == (parent.direction == .ltr)
            let animationDirection: UIPageViewController.NavigationDirection = goesLeft ? .reverse : .forward
            transitioning = true
            parent.onTransition()
            let pages: [UIViewController] =
                if let color = parent.backside {
                    [host(for: destination), backHost(for: parent.current, color: color)]
                } else {
                    [host(for: destination)]
                }
            controller.setViewControllers(pages, direction: animationDirection, animated: true) {
                [weak self, weak controller] finished in
                guard let self, let controller else {
                    _ = settle(false)
                    return
                }
                self.transitioning = false
                if settle(finished) { return }
                guard let current = self.parent?.current else { return }
                controller.setViewControllers([self.host(for: current)], direction: .forward, animated: false)
            }
        }
        func update(_ parent: NativeReaderCurl, controller: UIPageViewController) {
            self.parent = parent
            self.controller = controller
            if edgeTap == nil {
                let gesture = UITapGestureRecognizer(target: self, action: #selector(edgeTapped(_:)))
                gesture.delegate = self
                controller.view.addGestureRecognizer(gesture)
                edgeTap = gesture
            }
            controller.gestureRecognizers.forEach { $0.isEnabled = parent.enabled && !verticalTouch }
            if transitioning {
                if let turn = parent.programmaticTurn, turn.id != lastProgrammaticTurn {
                    lastProgrammaticTurn = turn.id
                    DispatchQueue.main.async { _ = turn.settle(false) }
                }
                return
            }
            let pages = [parent.previous, parent.current, parent.next].compactMap { $0 }
            let ids = Set(pages.map(\.id))
            hosts = hosts.filter { ids.contains($0.key) }
            backHosts = backHosts.filter { ids.contains($0.key) }
            for page in pages {
                if let host = hosts[page.id] { host.rootView = parent.content(page) }
                if let host = backHosts[page.id], let color = parent.backside {
                    host.rootView = AnyView(color.ignoresSafeArea().accessibilityHidden(true))
                }
            }
            let visible = host(for: parent.current)
            if controller.viewControllers?.first !== visible {
                controller.setViewControllers([visible], direction: .forward, animated: false)
            }
            if axisObserver == nil {
                let gesture = CurlAxisObserver()
                gesture.delegate = self
                gesture.cancelsTouchesInView = false
                gesture.delaysTouchesBegan = false
                gesture.onVertical = { [weak self] in
                    self?.verticalTouch = true
                    self?.pagePans.forEach { $0.isEnabled = false }
                }
                gesture.onEnd = { [weak self] in
                    self?.verticalTouch = false
                    self?.pagePans.forEach { $0.isEnabled = self?.parent?.enabled == true }
                }
                controller.view.addGestureRecognizer(gesture)
                axisObserver = gesture
                pagePans = controller.gestureRecognizers.compactMap { $0 as? UIPanGestureRecognizer }
            }
            DispatchQueue.main.async { [weak self, weak visible] in
                guard let view = visible?.view else { return }
                self?.prioritizePageTurns(in: view)
            }
            if let turn = parent.programmaticTurn, turn.id != lastProgrammaticTurn {
                lastProgrammaticTurn = turn.id
                DispatchQueue.main.async { [weak self, weak controller] in
                    guard let self, let controller, self.parent?.programmaticTurn?.id == turn.id else {
                        _ = turn.settle(false)
                        return
                    }
                    self.animate(turn.destination, turn: turn.turn, in: controller, settle: turn.settle)
                }
            }
        }

        private func host(for context: ReaderModel.RenderedPageContext) -> UIHostingController<AnyView> {
            if let host = hosts[context.id] { return host }
            let host = UIHostingController(rootView: parent!.content(context))
            host.view.backgroundColor = .clear
            hosts[context.id] = host
            return host
        }

        private func backHost(for context: ReaderModel.RenderedPageContext, color: Color) -> UIHostingController<AnyView> {
            if let host = backHosts[context.id] { return host }
            let host = UIHostingController(rootView: AnyView(color.ignoresSafeArea().accessibilityHidden(true)))
            backHosts[context.id] = host
            return host
        }

        private func doubledPages(_ parent: NativeReaderCurl, color: Color) -> [UIViewController] {
            let pages = parent.direction == .ltr
                ? [parent.previous, parent.current, parent.next]
                : [parent.next, parent.current, parent.previous]
            return pages.compactMap { $0 }.flatMap {
                parent.direction == .rtl ? [host(for: $0), backHost(for: $0, color: color)] : [backHost(for: $0, color: color), host(for: $0)]
            }
        }

        private func neighbor(before: Bool) -> UIViewController? {
            guard let parent else { return nil }
            let previous = before == (parent.direction == .ltr)
            return (previous ? parent.previous : parent.next).map(host(for:))
        }

        func pageViewController(_ pageViewController: UIPageViewController, viewControllerBefore viewController: UIViewController) -> UIViewController? {
            if let parent, let color = parent.backside {
                let pages = doubledPages(parent, color: color)
                guard let index = pages.firstIndex(of: viewController), index > 0 else { return nil }
                return pages[index - 1]
            }
            guard viewController === pageViewController.viewControllers?.first else { return nil }
            return neighbor(before: true)
        }

        func pageViewController(_ pageViewController: UIPageViewController, viewControllerAfter viewController: UIViewController) -> UIViewController? {
            if let parent, let color = parent.backside {
                let pages = doubledPages(parent, color: color)
                guard let index = pages.firstIndex(of: viewController), index + 1 < pages.count else { return nil }
                return pages[index + 1]
            }
            guard viewController === pageViewController.viewControllers?.first else { return nil }
            return neighbor(before: false)
        }

        func pageViewController(_ pageViewController: UIPageViewController, willTransitionTo pendingViewControllers: [UIViewController]) {
            guard let parent, let target = pendingViewControllers.first else { return }
            transitioning = true
            let page = [parent.previous, parent.next].compactMap { $0 }.first { hosts[$0.id] === target }
            if let destination = page ?? (parent.backside != nil ? parent.current : nil) {
                pending = (destination, parent.navigationRevision, parent.current.id, parent.makeTurnWitness())
            } else {
                pending = nil
            }
            parent.onTransition()
        }

        func pageViewController(_ pageViewController: UIPageViewController, didFinishAnimating finished: Bool, previousViewControllers: [UIViewController], transitionCompleted completed: Bool) {
            transitioning = false
            defer { pending = nil }
            guard let parent else { return }
            if completed, let pending {
                let destination =
                    parent.backside == nil
                    ? pending.page
                    : [parent.previous, parent.next].compactMap { $0 }.first { candidate in
                        pageViewController.viewControllers?.contains(where: { hosts[candidate.id] === $0 }) == true
                    }
                if let destination, parent.commit(destination, pending.revision, pending.originID, pending.witness) {
                    return
                }
            }
            let visible = host(for: parent.current)
            if pageViewController.viewControllers?.first !== visible {
                pageViewController.setViewControllers([visible], direction: .forward, animated: false)
            }
        }
    }
}
