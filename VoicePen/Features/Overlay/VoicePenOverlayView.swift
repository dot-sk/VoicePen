import SwiftUI

struct VoicePenOverlayView: View {
    @ObservedObject var viewModel: OverlayViewModel
    @Environment(\.colorScheme) private var colorScheme

    private var waveformProvider: RecordingWaveformProvider {
        guard viewModel.captureStart != nil else { return { .zero } }
        return viewModel.recordingWaveformProvider
    }

    var body: some View {
        let theme = VoicePenTheme.resolve(colorScheme)
        VoicePenDictationHUD(
            bubble: viewModel.bubble, isRecording: viewModel.state.isRecording,
            waveformProvider: waveformProvider, captureStart: viewModel.captureStart,
            cancelAction: viewModel.onCancelTranscription
        )
        .scaleEffect(viewModel.collapsing ? 0.12 : 1, anchor: .bottom)
        .opacity(viewModel.collapsing ? 0 : 1)
        .animation(viewModel.collapsing ? .easeIn(duration: 0.18) : nil, value: viewModel.collapsing)
        .environment(\.voicePenTheme, theme)
        .tint(theme.blue)
        .frame(width: OverlayState.panelSize.width, height: OverlayState.panelSize.height)
    }
}
