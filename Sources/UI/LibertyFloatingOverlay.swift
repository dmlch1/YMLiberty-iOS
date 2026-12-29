import UIKit
import SwiftUI

/// Компактный стеклянный значок поверх Яндекс Музыки с индикатором подмены трека.
@objc(LibertyFloatingOverlay)
@objcMembers
public final class LibertyFloatingOverlay: NSObject {
    public static let shared = LibertyFloatingOverlay()

    private let buttonSize: CGFloat = 46
    private let edgeMargin: CGFloat = 12

    private weak var containerView: UIView?
    private weak var statusDot: UIView?
    private weak var borderLayer: CAGradientLayer?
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
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(refreshBadgeState),
            name: LibertyDatabase.didUpdateNotification,
            object: nil
        )

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.attachIfNeeded()
        }
    }

    public func resetButtonPosition() {
        LibertyConfig.shared.savedButtonPosition = nil
        guard let view = containerView, let window = view.superview else { return }
        let defaultPos = defaultCenter(in: window)
        UIView.animate(withDuration: 0.28, delay: 0, usingSpringWithDamping: 0.78, initialSpringVelocity: 0.4) {
            view.center = self.clampedPoint(defaultPos, in: window)
        }
    }

    @objc private func refreshBadgeState() {
        DispatchQueue.main.async { [weak self] in
            guard let self, let dot = self.statusDot else { return }
            let info = LibertyDatabase.shared.currentTrackInfo()
            let isOn = LibertyConfig.shared.isEnabled
            let activeColor: UIColor = !isOn ? .systemGray : (info.isReplaced ? UIColor(red: 0.20, green: 0.88, blue: 0.50, alpha: 1.0) : UIColor(red: 1.0, green: 0.80, blue: 0.0, alpha: 1.0))
            UIView.animate(withDuration: 0.22) {
                dot.backgroundColor = activeColor
                dot.layer.shadowColor = activeColor.cgColor
                dot.layer.shadowOpacity = isOn ? 0.9 : 0.0
            }
        }
    }

    @objc private func attachIfNeeded() {
        guard !isHiddenForSession else { return }
        guard let window = activeKeyWindow() else { return }

        if let existing = containerView, existing.superview === window {
            window.bringSubviewToFront(existing)
            refreshBadgeState()
            return
        }

        containerView?.removeFromSuperview()

        let container = UIView(frame: CGRect(x: 0, y: 0, width: buttonSize, height: buttonSize))
        container.backgroundColor = .clear
        container.layer.shadowColor = UIColor.black.cgColor
        container.layer.shadowOpacity = 0.45
        container.layer.shadowRadius = 10
        container.layer.shadowOffset = CGSize(width: 0, height: 5)

        // Градиентное кольцо (золото -> тёплый янтарь)
        let grad = CAGradientLayer()
        grad.frame = container.bounds
        grad.cornerRadius = buttonSize / 2
        grad.colors = [
            UIColor(red: 1.0, green: 0.86, blue: 0.15, alpha: 0.95).cgColor,
            UIColor(red: 1.0, green: 0.52, blue: 0.05, alpha: 0.95).cgColor
        ]
        grad.startPoint = CGPoint(x: 0, y: 0)
        grad.endPoint = CGPoint(x: 1, y: 1)
        container.layer.addSublayer(grad)
        self.borderLayer = grad

        // Внутренний тёмный матовый круг
        let inset: CGFloat = 2
        let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
        blur.frame = container.bounds.insetBy(dx: inset, dy: inset)
        blur.layer.cornerRadius = (buttonSize - inset * 2) / 2
        blur.clipsToBounds = true
        blur.backgroundColor = UIColor(red: 0.07, green: 0.08, blue: 0.11, alpha: 0.72)
        blur.isUserInteractionEnabled = false
        container.addSubview(blur)

        // Иконка молнии
        let iconView = UIImageView()
        let symCfg = UIImage.SymbolConfiguration(pointSize: 18, weight: .bold)
        iconView.image = UIImage(systemName: "bolt.fill", withConfiguration: symCfg)
        iconView.tintColor = UIColor(red: 1.0, green: 0.84, blue: 0.18, alpha: 1.0)
        iconView.contentMode = .scaleAspectFit
        iconView.frame = CGRect(x: 0, y: 0, width: 22, height: 22)
        iconView.center = CGPoint(x: buttonSize / 2, y: buttonSize / 2)
        iconView.isUserInteractionEnabled = false
        container.addSubview(iconView)

        // Живой индикатор статуса (зелёный = трек подменён, жёлтый = готов, серый = выключен)
        let dotSize: CGFloat = 10
        let dot = UIView(frame: CGRect(x: buttonSize - dotSize + 1, y: 1, width: dotSize, height: dotSize))
        dot.layer.cornerRadius = dotSize / 2
        dot.layer.borderWidth = 1.5
        dot.layer.borderColor = UIColor(red: 0.07, green: 0.08, blue: 0.11, alpha: 1.0).cgColor
        dot.layer.shadowRadius = 4
        dot.layer.shadowOffset = .zero
        dot.isUserInteractionEnabled = false
        container.addSubview(dot)
        self.statusDot = dot

        let savedPos = LibertyConfig.shared.savedButtonPosition
        container.center = clampedPoint(savedPos ?? defaultCenter(in: window), in: window)

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        container.addGestureRecognizer(tap)
        container.addGestureRecognizer(pan)

        window.addSubview(container)
        window.bringSubviewToFront(container)
        self.containerView = container
        refreshBadgeState()
    }

    @objc private func handleTap() {
        let gen = UIImpactFeedbackGenerator(style: .light)
        gen.impactOccurred()

        if let view = containerView {
            UIView.animate(withDuration: 0.08, animations: {
                view.transform = CGAffineTransform(scaleX: 0.90, y: 0.90)
            }) { _ in
                UIView.animate(withDuration: 0.18, delay: 0, usingSpringWithDamping: 0.65, initialSpringVelocity: 0.5) {
                    view.transform = .identity
                }
            }
        }

        guard let rootVC = topMostViewController() else { return }
        let settingsView = LibertySettingsView(
            onResetPosition: { [weak self] in
                self?.resetButtonPosition()
            },
            onHideButton: { [weak self] in
                self?.isHiddenForSession = true
                self?.containerView?.removeFromSuperview()
            }
        )
        let hosting = UIHostingController(rootView: settingsView)
        hosting.overrideUserInterfaceStyle = .dark
        hosting.modalPresentationStyle = .pageSheet
        if let sheet = hosting.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
            sheet.preferredCornerRadius = 26
        }
        rootVC.present(hosting, animated: true)
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        guard let view = containerView, let window = view.superview else { return }
        let translation = gesture.translation(in: window)

        switch gesture.state {
        case .began:
            UIView.animate(withDuration: 0.12) {
                view.transform = CGAffineTransform(scaleX: 1.07, y: 1.07)
            }
        case .changed:
            let nextCenter = CGPoint(x: view.center.x + translation.x, y: view.center.y + translation.y)
            view.center = clampedPoint(nextCenter, in: window)
            gesture.setTranslation(.zero, in: window)
        case .ended, .cancelled:
            let snapToLeft = view.center.x < window.bounds.width / 2
            let targetX = snapToLeft
                ? (edgeMargin + buttonSize / 2)
                : (window.bounds.width - edgeMargin - buttonSize / 2)
            let snapped = clampedPoint(CGPoint(x: targetX, y: view.center.y), in: window)

            UIView.animate(withDuration: 0.28, delay: 0, usingSpringWithDamping: 0.78, initialSpringVelocity: 0.5) {
                view.transform = .identity
                view.center = snapped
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
