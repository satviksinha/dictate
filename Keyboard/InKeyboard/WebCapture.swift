import Foundation
import UIKit
import WebKit

/// Microphone audio for the keyboard. iOS refuses a keyboard that records through
/// AVAudioSession, but a web page may ask for the microphone, and WebKit then records in its
/// own process under the app's microphone permission. So a hidden web view runs a page that
/// captures audio and posts it here as 16-bit mono chunks. The same approach as Hex's keyboard
/// (github.com/anomalyco/hex, MIT). iOS shows this microphone use as "Unknown".
@MainActor
final class WebCapture: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    enum Event {
        case started(sampleRate: Double, microphone: String)
        case chunk(Data)
        case failed(String)
    }

    var onEvent: ((Event) -> Void)?

    private let webView: WKWebView
    private var loaded = false
    private var wantsStart = false
    private var stopped: CheckedContinuation<Void, Never>?

    init(host: UIView) {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 2, height: 2), configuration: configuration)
        super.init()
        configuration.userContentController.add(WeakHandler(self), name: "dictate")
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.isUserInteractionEnabled = false
        webView.alpha = 0.02
        host.addSubview(webView)
        // An https base URL makes the page a secure context, which getUserMedia requires.
        // Nothing is loaded from the network: the page is the string below.
        webView.loadHTMLString(Self.page, baseURL: URL(string: "https://keyboard.dictate.local/"))
    }

    func start() {
        guard loaded else {
            wantsStart = true
            return
        }
        webView.evaluateJavaScript("dictateStart()")
    }

    /// Lets go of the microphone. Returns once the page has handed over its last chunk.
    func stop() async {
        wantsStart = false
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            stopped = continuation
            webView.evaluateJavaScript("dictateStop()")
            // The page answers within a few milliseconds. Never wait on it for long.
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(700))
                self?.pageStopped()
            }
        }
    }

    private func pageStopped() {
        stopped?.resume()
        stopped = nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loaded = true
        if wantsStart {
            wantsStart = false
            webView.evaluateJavaScript("dictateStart()")
        }
    }

    func webView(
        _ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
        decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void
    ) {
        // The page is ours and only ever asks for the microphone, which the user granted to Dictate.
        decisionHandler(type == .microphone ? .grant : .deny)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        loaded = false
        pageStopped()
        onEvent?(.failed("web content process ended"))
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
        switch type {
        case "started":
            let name = (body["device"] as? String) ?? ""
            onEvent?(.started(
                sampleRate: (body["rate"] as? Double) ?? 48_000, microphone: name.isEmpty ? "Microphone" : name))
        case "pcm":
            guard let encoded = body["data"] as? String, let data = Data(base64Encoded: encoded) else { return }
            onEvent?(.chunk(data))
        case "stopped":
            pageStopped()
        case "error":
            onEvent?(.failed((body["message"] as? String) ?? "unknown"))
        default:
            break
        }
    }

    private static let page = """
        <!doctype html><meta charset="utf-8"><script>
        let ctx, stream, source, node, running = false;
        const post = (m) => webkit.messageHandlers.dictate.postMessage(m);
        async function dictateStart() {
          if (running) return;
          running = true;
          try {
            stream = await navigator.mediaDevices.getUserMedia({ audio: {
              channelCount: 1, echoCancellation: false, noiseSuppression: false, autoGainControl: false } });
            ctx = new AudioContext();
            await ctx.resume();
            if (!running) { stream.getTracks().forEach((t) => t.stop()); ctx.close(); return; }
            source = ctx.createMediaStreamSource(stream);
            node = ctx.createScriptProcessor(4096, 1, 1);
            node.onaudioprocess = (event) => {
              if (!running) return;
              const input = event.inputBuffer.getChannelData(0);
              const pcm = new Int16Array(input.length);
              for (let i = 0; i < input.length; i++) {
                const s = Math.max(-1, Math.min(1, input[i]));
                pcm[i] = s < 0 ? s * 0x8000 : s * 0x7fff;
              }
              const bytes = new Uint8Array(pcm.buffer);
              let binary = "";
              for (let i = 0; i < bytes.length; i += 0x8000)
                binary += String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000));
              post({ type: "pcm", data: btoa(binary) });
            };
            source.connect(node);
            node.connect(ctx.destination);
            post({ type: "started", rate: ctx.sampleRate, device: stream.getAudioTracks()[0].label });
          } catch (error) {
            running = false;
            post({ type: "error", message: (error && (error.name + ": " + error.message)) || String(error) });
          }
        }
        async function dictateStop() {
          running = false;
          try { node && node.disconnect(); source && source.disconnect(); } catch (e) {}
          if (stream) stream.getTracks().forEach((t) => t.stop());
          if (ctx) { try { await ctx.close(); } catch (e) {} }
          ctx = stream = source = node = null;
          post({ type: "stopped" });
        }
        </script>
        """
}

/// The web view's content controller keeps its handlers alive; this keeps it from keeping us.
private final class WeakHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?

    init(_ target: WKScriptMessageHandler) {
        self.target = target
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(controller, didReceive: message)
    }
}
