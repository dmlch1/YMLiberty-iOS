import UIKit
import SwiftUI

/// Компактный перетаскиваемый значок поверх Яндекс Музыки.
@objc(LibertyFloatingOverlay)
@objcMembers
public final class LibertyFloatingOverlay: NSObject {
    public static let shared = LibertyFloatingOverlay()

    private let buttonSize: CGFloat = 44
    private let edgeMargin: CGFloat = 12

    private weak var floatingButton: UIButton?
    private var isHiddenForSession = false
    private var isInstalled = false

    private override init() {
        super.init()
    }

    public func install() {
        guard !isInstalled else { return }
        isInstalled = true

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(attachIfNeeded),
            name: UIApplication.didBecomeActiveNotification,
            object: nil
        )

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.attachIfNeeded()
        }
    }

    public func resetButtonPosition() {
        LibertyConfig.shared.savedButtonPosition = nil
        guard let button = floatingButton, let window = button.superview else { return }
        let defaultPos = defaultCenter(in: window)
        UIView.animate(withDuration: 0.25) {
            button.center = self.clampedPoint(defaultPos, in: window)
        }
    }

    @objc private func attachIfNeeded() {
        guard !isHiddenForSession else { return }
        guard let window = activeKeyWindow() else { return }

        if let existing = floatingButton, existing.superview === window {
            window.bringSubviewToFront(existing)
            return
        }

        floatingButton?.removeFromSuperview()

        let button = UIButton(type: .system)
        button.frame = CGRect(x: 0, y: 0, width: buttonSize, height: buttonSize)
        button.layer.cornerRadius = buttonSize / 2
        button.backgroundColor = UIColor.black.withAlphaComponent(0.75)
        button.layer.borderWidth = 1.5
        button.layer.borderColor = UIColor.systemYellow.withAlphaComponent(0.9).cgColor
        button.layer.shadowColor = UIColor.black.cgColor
        button.layer.shadowOpacity = 0.35
        button.layer.shadowRadius = 6
        button.layer.shadowOffset = CGSize(width: 0, height: 3)

        let config = UIImage.SymbolConfiguration(pointSize: 18, weight: .bold)
        let icon = UIImage(systemName: "bolt.fill", withConfiguration: config)
        button.setImage(icon, for: .normal)
        button.tintColor = .systemYellow

        let savedPos = LibertyConfig.shared.savedButtonPosition
        button.center = clampedPoint(savedPos ?? defaultCenter(in: window), in: window)

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        button.addGestureRecognizer(tap)
        button.addGestureRecognizer(pan)

        window.addSubview(button)
        window.bringSubviewToFront(button)
        self.floatingButton = button
    }

    @objc private func handleTap() {
        guard let rootVC = topMostViewController() else { return }
        let settingsView = LibertySettingsView(
            onResetPosition: { [weak self] in
                self?.resetButtonPosition()
            },
            onHideButton: { [weak self] in
                self?.isHiddenForSession = true
                self?.floatingButton?.removeFromSuperview()
            }
        )
        let hosting = UIHostingController(rootView: settingsView)
        hosting.modalPresentationStyle = .pageSheet
        if let sheet = hosting.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
        }
        rootVC.present(hosting, animated: true)
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        guard let button = floatingButton, let window = button.superview else { return }
        let translation = gesture.translation(in: window)

        switch gesture.state {
        case .changed:
            let nextCenter = CGPoint(x: button.center.x + translation.x, y: button.center.y + translation.y)
            button.center = clampedPoint(nextCenter, in: window)
            gesture.setTranslation(.zero, in: window)

        case .ended, .cancelled:
            let snapToLeft = button.center.x < window.bounds.width / 2
            let targetX = snapToLeft
                ? (edgeMargin + buttonSize / 2)
                : (window.bounds.width - edgeMargin - buttonSize / 2)
            let snapped = clampedPoint(CGPoint(x: targetX, y: button.center.y), in: window)

            UIView.animate(withDuration: 0.25, delay: 0, usingSpringWithDamping: 0.8, initialSpringVelocity: 0.5) {
                button.center = snapped
            }
            LibertyConfig.shared.savedButtonPosition = snapped

        default:
            break
        }
    }

    private func defaultCenter(in view: UIView) -> CGPoint {
        CGPoint(
            x: view.bounds.width - edgeMargin - buttonSize / 2,
            y: view.bounds.height * 0.35
        )
    }

    private func clampedPoint(_ point: CGPoint, in view: UIView) -> CGPoint {
        let insets = view.safeAreaInsets
        let minX = insets.left + edgeMargin + buttonSize / 2
        let maxX = view.bounds.width - insets.right - edgeMargin - buttonSize / 2
        let minY = insets.top + edgeMargin + buttonSize / 2
        let maxY = view.bounds.height - insets.bottom - edgeMargin - buttonSize / 2
        return CGPoint(
            x: min(max(point.x, minX), maxX),
            y: min(max(point.y, minY), maxY)
        )
    }

    private func activeKeyWindow() -> UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)
            ?? UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows)
                .first
    }

    private func topMostViewController() -> UIViewController? {
        guard var top = activeKeyWindow()?.rootViewController else { return nil }
        while let presented = top.presentedViewController {
            top = presented
        }
        return top
    }
}
