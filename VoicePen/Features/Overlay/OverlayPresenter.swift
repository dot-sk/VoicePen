import Foundation

protocol OverlayPresenter: AnyObject {
    @MainActor func show(_ state: OverlayState)
    @MainActor func update(_ state: OverlayState)
    @MainActor func updatePreview(_ text: String)
    @MainActor func hide(after delay: TimeInterval)
    @MainActor func cancelFeedback()
    @MainActor func endCaptureClock()
}

extension OverlayPresenter {
    @MainActor func cancelFeedback() { hide(after: 0) }
    @MainActor func endCaptureClock() {}
}
