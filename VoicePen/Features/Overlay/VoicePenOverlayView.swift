import SwiftUI

struct VoicePenOverlayView: View {
    @ObservedObject var viewModel: OverlayViewModel
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let theme = VoicePenTheme.resolve(colorScheme)
        VoicePenDictationHUD(
            bubble: viewModel.bubble, isRecording: viewModel.state.isRecording,
            levelProvider: viewModel.recordingLevelProvider, cancelAction: viewModel.onCancelTranscription
        )
        .environment(\.voicePenTheme, theme)
        .tint(theme.blue)
        .frame(width: OverlayState.panelSize.width, height: OverlayState.panelSize.height)
    }
}
