import SwiftUI
import WebKit

/// Where the child's YouTube player may go: nowhere but its own page.
///
/// The touch layer over the player already keeps taps away from YouTube's
/// links. This is the second lock, for a tap that gets past it or a page that
/// tries to move by itself.
enum YouTubePlayerNavigation {
    /// The origin the player page is served under. Must not be a YouTube
    /// domain, or the embed is treated as framed by YouTube itself.
    static let origin = "https://localhost"

    enum Target {
        /// The page itself.
        case mainFrame
        /// A frame inside the page, such as YouTube's embed.
        case subframe
        /// A new window or tab.
        case newWindow
    }

    static func isAllowed(_ url: URL?, target: Target, isLink: Bool) -> Bool {
        guard !isLink else { return false }
        switch target {
        case .mainFrame:
            // Only the page Burrow loads itself, and the empty one that
            // replaces it when the player closes.
            guard let url else { return false }
            return url.absoluteString == "about:blank"
                || (url.scheme == "https" && url.host() == "localhost")
        case .subframe:
            // The embed loads itself, and frames of its own, from hosts that
            // are YouTube's to choose; refusing one could break playback.
            return true
        case .newWindow:
            return false
        }
    }
}

/// Plays a YouTube video through the official inline embed.
///
/// The embed's JavaScript player API reports state changes back to the app, so
/// the playlist can move on when a video ends and a removed or private video can
/// be skipped without the child ever seeing an error.
///
/// When the player itself never arrives, there is nobody to report an error:
/// Screen Time limiting websites to an allowed list, for one, blocks YouTube's
/// player page or its video servers and leaves an empty frame. A watchdog turns
/// that silence into a failure, so the child is not left looking at nothing and
/// the parent area can say what to allow.
struct YouTubeWebView: UIViewRepresentable {
    let videoID: String

    /// Called when the video played to its end.
    let onFinished: () -> Void

    /// Called with a parent-facing description when the video cannot play.
    let onFailed: (String) -> Void

    /// Called when YouTube's player could not be loaded at all, so no YouTube
    /// video will play right now (a blocked website or no connection).
    let onUnreachable: () -> Void

    let onStartedPlaying: () -> Void
    let onPaused: () -> Void

    /// Called about twice a second while the video moves. Left out where only
    /// the sound is used.
    var onProgress: (PlaybackProgress) -> Void = { _ in }

    /// Drives the embed. The IFrame player can only be paused by calling into
    /// its JavaScript API, so the transport state has to be pushed in here.
    let isPlaying: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(
            onFinished: onFinished,
            onFailed: onFailed,
            onUnreachable: onUnreachable,
            onStartedPlaying: onStartedPlaying,
            onPaused: onPaused,
            onProgress: onProgress
        )
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        // Nothing is persisted between sessions: no cookies, no local storage.
        configuration.websiteDataStore = .nonPersistent()
        configuration.userContentController.add(context.coordinator, name: Coordinator.messageHandlerName)

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.bounces = false
        // The child never navigates the web view itself.
        webView.allowsBackForwardNavigationGestures = false
        webView.navigationDelegate = context.coordinator

        context.coordinator.load(videoID: videoID, into: webView)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.load(videoID: videoID, into: webView)
        context.coordinator.apply(isPlaying: isPlaying, to: webView)
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        coordinator.stopWatchdog()
        webView.configuration.userContentController.removeScriptMessageHandler(
            forName: Coordinator.messageHandlerName
        )
        webView.stopLoading()
        webView.loadHTMLString("", baseURL: nil)
    }

    @MainActor
    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        static let messageHandlerName = "burrow"

        private let onFinished: () -> Void
        private let onFailed: (String) -> Void
        private let onUnreachable: () -> Void
        private let onStartedPlaying: () -> Void
        private let onPaused: () -> Void
        private let onProgress: (PlaybackProgress) -> Void
        private var loadedVideoID: String?

        /// The transport state last pushed into the embed, so a command is only
        /// sent when it actually changes. The player also reports its own state
        /// back, and without this every report would bounce a command back at it.
        private var appliedIsPlaying: Bool?

        /// What the page has reported about the current video so far.
        private var playerIsReady = false
        private var hasStartedPlaying = false
        private var hasReportedFailure = false

        /// Fires when a video that should be playing has not started in time.
        private var watchdog: Task<Void, Never>?

        init(
            onFinished: @escaping () -> Void,
            onFailed: @escaping (String) -> Void,
            onUnreachable: @escaping () -> Void,
            onStartedPlaying: @escaping () -> Void,
            onPaused: @escaping () -> Void,
            onProgress: @escaping (PlaybackProgress) -> Void
        ) {
            self.onFinished = onFinished
            self.onFailed = onFailed
            self.onUnreachable = onUnreachable
            self.onStartedPlaying = onStartedPlaying
            self.onPaused = onPaused
            self.onProgress = onProgress
        }

        /// Pushes the transport state into the embed's JavaScript player.
        func apply(isPlaying: Bool, to webView: WKWebView) {
            guard appliedIsPlaying != isPlaying else { return }
            appliedIsPlaying = isPlaying
            // Only a video that is meant to be playing can be late. A pause
            // before the first frame stops the clock; playing starts it again.
            if isPlaying {
                startWatchdog()
            } else {
                stopWatchdog()
            }
            // `player` only exists once the IFrame API has finished loading; a
            // command that arrives before then is dropped rather than throwing.
            let call = isPlaying ? "playVideo" : "pauseVideo"
            webView.evaluateJavaScript(
                "if (window.player && window.player.\(call)) { window.player.\(call)(); }"
            )
        }

        func load(videoID: String, into webView: WKWebView) {
            guard loadedVideoID != videoID else { return }
            loadedVideoID = videoID
            // A fresh page autoplays, so whatever was pushed into the previous
            // one no longer describes this player.
            appliedIsPlaying = nil
            playerIsReady = false
            hasStartedPlaying = false
            hasReportedFailure = false
            startWatchdog()
            // The page must claim an origin of its own. Loading it as
            // youtube.com made the embed look like it was framed by YouTube
            // itself, which the player rejects with a 15x error for every
            // video. `localhost` is a legitimate secure origin.
            webView.loadHTMLString(
                Self.playerHTML(videoID: videoID),
                baseURL: URL(string: YouTubePlayerNavigation.origin)
            )
        }

        func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            guard let body = message.body as? [String: Any],
                  let event = body["event"] as? String else {
                return
            }

            switch event {
            case "ready":
                playerIsReady = true
            case "ended":
                onFinished()
            case "playing":
                hasStartedPlaying = true
                stopWatchdog()
                onStartedPlaying()
            case "paused":
                onPaused()
            case "progress":
                if let elapsed = body["elapsed"] as? Double,
                   let duration = body["duration"] as? Double,
                   let progress = PlaybackProgress(elapsed: elapsed, duration: duration) {
                    onProgress(progress)
                }
            case "unreachable":
                reportUnreachable()
            case "error":
                let code = body["code"] as? Int ?? -1
                // A script error before the player exists means YouTube's
                // player code never arrived intact: a blocked or failed load,
                // not something wrong with this one video.
                if code == -1 && !playerIsReady {
                    reportUnreachable()
                } else {
                    report(Self.message(forErrorCode: code))
                }
            default:
                break
            }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction
        ) async -> WKNavigationActionPolicy {
            let target: YouTubePlayerNavigation.Target
            if let frame = navigationAction.targetFrame {
                target = frame.isMainFrame ? .mainFrame : .subframe
            } else {
                target = .newWindow
            }
            let isAllowed = YouTubePlayerNavigation.isAllowed(
                navigationAction.request.url,
                target: target,
                isLink: navigationAction.navigationType == .linkActivated
            )
            return isAllowed ? .allow : .cancel
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            report(error.localizedDescription)
        }

        func webView(
            _ webView: WKWebView,
            didFailProvisionalNavigation navigation: WKNavigation!,
            withError error: Error
        ) {
            report(error.localizedDescription)
        }

        // MARK: - Watchdog

        /// How long a video may take to start before it counts as failed.
        /// Generous, because a slow connection is not a blocked one.
        static let startTimeout: Duration = .seconds(20)

        func startWatchdog() {
            guard !hasStartedPlaying, !hasReportedFailure else { return }
            watchdog?.cancel()
            watchdog = Task { [weak self] in
                try? await Task.sleep(for: Self.startTimeout)
                guard !Task.isCancelled else { return }
                self?.watchdogFired()
            }
        }

        func stopWatchdog() {
            watchdog?.cancel()
            watchdog = nil
        }

        private func watchdogFired() {
            watchdog = nil
            guard !hasStartedPlaying, !hasReportedFailure else { return }
            // Web content does not run while the app is in the background, so
            // time spent there says nothing about YouTube. Try again later.
            guard UIApplication.shared.applicationState == .active else {
                startWatchdog()
                return
            }
            if playerIsReady {
                // The player came, the video did not: its picture and sound
                // come from Google's video servers, which can be blocked on
                // their own, or this one video is stuck.
                report(YouTubeSupportNotice.didNotStart)
            } else {
                reportUnreachable()
            }
        }

        /// Every failure is reported once per video: the playlist moves on at
        /// the first one, and a late second one would skip the next video too.
        private func report(_ message: String) {
            guard !hasReportedFailure else { return }
            hasReportedFailure = true
            stopWatchdog()
            onFailed(message)
        }

        private func reportUnreachable() {
            guard !hasReportedFailure else { return }
            hasReportedFailure = true
            stopWatchdog()
            onUnreachable()
        }

        /// The YouTube IFrame API error codes, translated into something a
        /// parent can act on.
        private static func message(forErrorCode code: Int) -> String {
            switch code {
            case 2:
                return String(
                    localized: "This YouTube link is not valid.",
                    comment: "YouTube embed error"
                )
            case 5:
                return String(
                    localized: "This video cannot be played on this device.",
                    comment: "YouTube embed error"
                )
            case 100:
                return String(
                    localized: "Video unavailable — it was removed or made private.",
                    comment: "YouTube embed error"
                )
            case 101, 150:
                return String(
                    localized: "The owner of this video does not allow it to be played outside YouTube.",
                    comment: "YouTube embed error"
                )
            default:
                return String(
                    localized: "This video could not be played.",
                    comment: "YouTube embed error"
                )
            }
        }

        /// Privacy-enhanced host: no cookies are set until the child actually
        /// plays something.
        private static let playerHost = "https://www.youtube-nocookie.com"

        private static func playerHTML(videoID: String) -> String {
            // The identifier is validated by `YouTubeLink` before it is stored,
            // so only the 11 unreserved characters can reach this template.
            let safeID = videoID.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
            return """
            <!DOCTYPE html>
            <html>
            <head>
            <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no">
            <style>
              html, body { margin: 0; padding: 0; background: transparent; height: 100%; overflow: hidden; }
              #player { width: 100%; height: 100%; }
            </style>
            </head>
            <body>
            <div id="player"></div>
            <script>
              function post(payload) {
                window.webkit.messageHandlers.\(messageHandlerName).postMessage(payload);
              }
              var player;
            </script>
            <script src="https://www.youtube.com/iframe_api" onerror="post({ event: 'unreachable' })"></script>
            <script>

              // Clearing the caption track is the only thing that actually
              // removes subtitles. `cc_load_policy` does not suppress
              // auto-generated ones, and `unloadModule` leaves them running.
              function hideCaptions() {
                if (!player) { return; }
                try { player.setOption('captions', 'track', {}); } catch (e) {}
                try { player.setOption('cc', 'track', {}); } catch (e) {}
              }

              // The captions module only loads a second or two after playback
              // starts, so one call at that moment is too early to catch it.
              var captionSweep;
              function startCaptionSweep() {
                if (captionSweep) { return; }
                var ticks = 0;
                captionSweep = setInterval(function () {
                  hideCaptions();
                  ticks += 1;
                  if (ticks >= 10) { clearInterval(captionSweep); captionSweep = null; }
                }, 700);
              }

              // The player has no event for its position, so it is asked. Only a
              // change is reported, which keeps a paused video quiet.
              var lastElapsed = -1;
              function reportProgress() {
                try {
                  var elapsed = player.getCurrentTime();
                  var duration = player.getDuration();
                  if (!(duration > 0) || elapsed === lastElapsed) { return; }
                  lastElapsed = elapsed;
                  post({ event: 'progress', elapsed: elapsed, duration: duration });
                } catch (e) {}
              }

              function onYouTubeIframeAPIReady() {
                player = new YT.Player('player', {
                  host: '\(playerHost)',
                  videoId: '\(safeID)',
                  playerVars: {
                    playsinline: 1,
                    autoplay: 1,
                    controls: 0,
                    disablekb: 1,
                    fs: 0,
                    rel: 0,
                    modestbranding: 1,
                    iv_load_policy: 3,
                    cc_load_policy: 0,
                    origin: '\(YouTubePlayerNavigation.origin)'
                  },
                  events: {
                    onReady: function (event) {
                      post({ event: 'ready' });
                      setInterval(reportProgress, 500);
                      event.target.playVideo();
                    },
                    onStateChange: function (event) {
                      hideCaptions();
                      if (event.data === YT.PlayerState.ENDED) { post({ event: 'ended' }); }
                      else if (event.data === YT.PlayerState.PLAYING) {
                        startCaptionSweep();
                        post({ event: 'playing' });
                      }
                      else if (event.data === YT.PlayerState.PAUSED) { post({ event: 'paused' }); }
                    },
                    onError: function (event) { post({ event: 'error', code: event.data }); }
                  }
                });
              }
              window.addEventListener('error', function () { post({ event: 'error', code: -1 }); });
            </script>
            </body>
            </html>
            """
        }
    }
}
