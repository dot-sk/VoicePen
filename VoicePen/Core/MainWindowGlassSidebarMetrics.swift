import AppKit
import SwiftUI

enum MainWindowGlassSidebarMetrics {
    static let sidebarWidth: CGFloat = 66
    static let islandInset: CGFloat = 7
    static let columnWidth = sidebarWidth + 2 * islandInset
    static let cornerRadius: CGFloat = 20
    static let windowCornerRadius: CGFloat = 20
    static let material: NSVisualEffectView.Material = .sidebar

    static let trafficLightTopInset: CGFloat = 20
    static let trafficLightGap: CGFloat = 5
    static let mascotTopPadding: CGFloat = 60
    static let mascotSize: CGFloat = 36
    static let mascotBottomPadding: CGFloat = 43
    static let buttonSize: CGFloat = 40
    static let iconSpacing: CGFloat = 7
    static let activityTopPadding: CGFloat = 24
    static let bottomPadding: CGFloat = 13
}

struct MainWindowGlassSidebarBackground: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let cornerRadius: CGFloat

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        configure(view)
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        configure(nsView)
    }

    private func configure(_ view: NSVisualEffectView) {
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        view.wantsLayer = true
        view.layer?.cornerRadius = cornerRadius
        view.layer?.masksToBounds = true
    }
}
