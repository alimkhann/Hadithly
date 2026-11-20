#if DEBUG
import SwiftUI
import UIKit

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
        let controller = UIPageViewController(transitionStyle: .pageCurl, navigationOrientation: .horizontal)
        controller.dataSource = context.coordinator
        controller.delegate = context.coordinator
        controller.setViewControllers([context.coordinator.pages[0]], direction: .forward, animated: false)
        return controller
    }

    func updateUIViewController(_ controller: UIPageViewController, context: Context) {}

    final class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
        @Binding var page: Int
        let pages: [UIViewController]

        init(page: Binding<Int>) {
            _page = page
            pages = (0..<3).map { index in
                let host = UIHostingController(rootView: NativeCurlProbePage(index: index))
                host.view.backgroundColor = .systemBackground
                return host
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
            guard completed, let visible = pageViewController.viewControllers?.first, let index = pages.firstIndex(of: visible) else { return }
            page = index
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

struct NativeReaderCurl: UIViewControllerRepresentable {
    let current: ReaderModel.RenderedPageContext
    let previous: ReaderModel.RenderedPageContext?
    let next: ReaderModel.RenderedPageContext?
    let direction: HorizontalDirection
    let navigationRevision: Int
    let enabled: Bool
    let content: (ReaderModel.RenderedPageContext) -> AnyView
    let commit: (ReaderModel.RenderedPageContext, Int, String) -> Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIViewController(context: Context) -> UIPageViewController {
        let controller = UIPageViewController(transitionStyle: .pageCurl, navigationOrientation: .horizontal)
        controller.dataSource = context.coordinator
        controller.delegate = context.coordinator
        context.coordinator.update(self, controller: controller)
        return controller
    }

    func updateUIViewController(_ controller: UIPageViewController, context: Context) {
        context.coordinator.update(self, controller: controller)
    }

    final class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
        private var parent: NativeReaderCurl?
        private var hosts: [String: UIHostingController<AnyView>] = [:]
        private var transitioning = false
        private var pending: (ReaderModel.RenderedPageContext, Int, String)?
        func update(_ parent: NativeReaderCurl, controller: UIPageViewController) {
            self.parent = parent
            controller.gestureRecognizers.forEach { $0.isEnabled = parent.enabled }
            guard !transitioning else { return }
            let pages = [parent.previous, parent.current, parent.next].compactMap { $0 }
            let ids = Set(pages.map(\.id))
            hosts = hosts.filter { ids.contains($0.key) }
            for page in pages {
                if let host = hosts[page.id] { host.rootView = parent.content(page) }
            }
            let visible = host(for: parent.current)
            if controller.viewControllers?.first !== visible {
                controller.setViewControllers([visible], direction: .forward, animated: false)
            }
        }

        private func host(for context: ReaderModel.RenderedPageContext) -> UIHostingController<AnyView> {
            if let host = hosts[context.id] { return host }
            let host = UIHostingController(rootView: parent!.content(context))
            host.view.backgroundColor = .clear
            hosts[context.id] = host
            return host
        }

        private func neighbor(before: Bool) -> UIViewController? {
            guard let parent else { return nil }
            let previous = before == (parent.direction == .ltr)
            return (previous ? parent.previous : parent.next).map(host(for:))
        }

        func pageViewController(_ pageViewController: UIPageViewController, viewControllerBefore viewController: UIViewController) -> UIViewController? {
            guard viewController === pageViewController.viewControllers?.first else { return nil }
            return neighbor(before: true)
        }

        func pageViewController(_ pageViewController: UIPageViewController, viewControllerAfter viewController: UIViewController) -> UIViewController? {
            guard viewController === pageViewController.viewControllers?.first else { return nil }
            return neighbor(before: false)
        }

        func pageViewController(_ pageViewController: UIPageViewController, willTransitionTo pendingViewControllers: [UIViewController]) {
            guard let parent, let target = pendingViewControllers.first else { return }
            transitioning = true
            let page = [parent.previous, parent.next].compactMap { $0 }.first { hosts[$0.id] === target }
            pending = page.map { ($0, parent.navigationRevision, parent.current.id) }
        }

        func pageViewController(_ pageViewController: UIPageViewController, didFinishAnimating finished: Bool, previousViewControllers: [UIViewController], transitionCompleted completed: Bool) {
            transitioning = false
            defer { pending = nil }
            guard let parent else { return }
            if completed, let pending, parent.commit(pending.0, pending.1, pending.2) { return }
            let visible = host(for: parent.current)
            if pageViewController.viewControllers?.first !== visible {
                pageViewController.setViewControllers([visible], direction: .forward, animated: false)
            }
        }
    }
}
#endif
