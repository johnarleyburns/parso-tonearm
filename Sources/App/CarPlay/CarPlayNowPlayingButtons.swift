#if !targetEnvironment(macCatalyst)
import CarPlay
import Combine
import MediaPlayer
import TonearmCore

/// The repeat button on CarPlay's Now Playing screen: off, repeat all, repeat one, the same steps
/// as the phone. Lives as long as the CarPlay connection.
@MainActor
final class CarPlayNowPlayingButtons {
    private var repeatObserver: AnyCancellable?

    init() {
        CPNowPlayingTemplate.shared.updateNowPlayingButtons([
            CPNowPlayingRepeatButton { _ in AudioPlayer.shared.cycleRepeatMode() }
        ])
        // CarPlay draws the button from this command's state, wherever the change came from.
        repeatObserver = AudioPlayer.shared.$repeatMode.sink { mode in
            MPRemoteCommandCenter.shared().changeRepeatModeCommand.currentRepeatType = switch mode {
            case .off: .off
            case .all: .all
            case .one: .one
            }
        }
    }
}
#endif
