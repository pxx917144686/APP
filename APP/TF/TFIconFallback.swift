import Foundation
import UIKit
import WebKit

@MainActor
final class TFIconFallback: NSObject, WKScriptMessageHandler {
    static let shared = TFIconFallback()
    static let handlerName = "tfIconFallback"

    private struct Entry: Codable {
        let url: String?
        let checkedAt: Date
    }

    private var entries: [String: Entry] = [:]
    private var inFlight: Set<String> = []
    private weak var webView: WKWebView?
    private let cacheFile: URL
    private let negativeTTL: TimeInterval = 6 * 60 * 60

    private override init() {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        cacheFile = documents.appendingPathComponent("tf-icon-fallback.json")
        super.init()
        if let data = try? Data(contentsOf: cacheFile),
           let decoded = try? JSONDecoder().decode([String: Entry].self, from: data) {
            entries = decoded
        }
    }

    func attach(to webView: WKWebView) {
        self.webView = webView
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == Self.handlerName,
              let body = message.body as? [String: Any],
              let key = body["key"] as? String,
              !key.isEmpty else { return }
        let name = (body["name"] as? String) ?? ""

        if let entry = entries[key] {
            if let url = entry.url {
                send(key: key, url: url)
                return
            }
            if Date().timeIntervalSince(entry.checkedAt) < negativeTTL { return }
        }
        guard !inFlight.contains(key) else { return }
        inFlight.insert(key)

        Task { [weak self] in
            let resolved = await Self.lookup(name: name)
            guard let self else { return }
            self.inFlight.remove(key)
            self.entries[key] = Entry(url: resolved, checkedAt: Date())
            self.persist()
            if let resolved { self.send(key: key, url: resolved) }
        }
    }

    private func send(key: String, url: String) {
        guard let webView else { return }
        let script = "window.__tfIconResolved && window.__tfIconResolved(\(literal(key)), \(literal(url)));"
        webView.evaluateJavaScript(script, completionHandler: nil)
    }

    private func literal(_ value: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [value]),
              let json = String(data: data, encoding: .utf8),
              json.count >= 2 else { return "\"\"" }
        return String(json.dropFirst().dropLast())
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(entries) else { return }
        try? data.write(to: cacheFile, options: .atomic)
    }

    private nonisolated static func lookup(name: String) async -> String? {
        let target = normalized(name)
        guard target.count >= 2 else { return nil }
        for country in ["us", "cn", "hk"] {
            guard var components = URLComponents(string: "https://itunes.apple.com/search") else { continue }
            components.queryItems = [
                URLQueryItem(name: "term", value: name),
                URLQueryItem(name: "entity", value: "software"),
                URLQueryItem(name: "limit", value: "25"),
                URLQueryItem(name: "country", value: country)
            ]
            guard let url = components.url else { continue }
            var request = URLRequest(url: url)
            request.timeoutInterval = 12
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  let http = response as? HTTPURLResponse,
                  http.statusCode == 200,
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let results = root["results"] as? [[String: Any]] else { continue }
            for item in results {
                guard let track = item["trackName"] as? String,
                      matches(normalized(track), target) else { continue }
                let raw = (item["artworkUrl512"] as? String)
                    ?? (item["artworkUrl100"] as? String)
                    ?? (item["artworkUrl60"] as? String)
                if let raw, raw.hasPrefix("http") {
                    return upgrade(raw)
                }
            }
        }
        return nil
    }

    private nonisolated static func normalized(_ value: String) -> String {
        let folded = value.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: .current)
        let mapped = folded.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " }
        return String(mapped).split(separator: " ").joined(separator: " ").lowercased()
    }

    private nonisolated static func matches(_ candidate: String, _ target: String) -> Bool {
        if candidate == target { return true }
        guard min(candidate.count, target.count) >= 5 else { return false }
        return candidate.hasPrefix(target + " ") || target.hasPrefix(candidate + " ")
    }

    private nonisolated static func upgrade(_ url: String) -> String {
        url.replacingOccurrences(of: "100x100bb", with: "200x200bb")
    }
    static let script = """
    (function () {
        if (location.hostname !== 'departures.to') { return; }
        if (window.__tfIconFallbackReady) {
            if (window.__tfIconScan) { window.__tfIconScan(); }
            return;
        }
        window.__tfIconFallbackReady = true;

        var CARD = 'a[href^="https:
        var SLOT = '.drop-shadow-1xl';
        var IMG_CLASS = 'rounded-[12.75px] border-[1px] border-black/[.25]';
        var PH_CLASS = 'tf-icon-ph';

        function keyFor(card) {
            var href = card.getAttribute('href') || '';
            var parts = href.split('/apps/');
            if (parts.length < 2) { return href; }
            return parts[1].split('?')[0].split('/')[0];
        }

        function nameFor(card) {
            var heading = card.querySelector('h3');
            if (!heading) { return ''; }
            var text = (heading.textContent || '').trim();
            var cut = text.indexOf('·');
            if (cut >= 0) { text = text.slice(0, cut); }
            return text.trim();
        }

        function letterFor(name) {
            var ch = (name || '').trim().charAt(0);
            return ch ? ch.toUpperCase() : '?';
        }

        function makePlaceholder(name) {
            var ph = document.createElement('div');
            ph.className = PH_CLASS;
            ph.textContent = letterFor(name);
            ph.style.cssText = 'width:57px;height:57px;border-radius:12.75px;display:flex;align-items:center;justify-content:center;font-size:24px;font-weight:600;color:#fff;background:linear-gradient(135deg,#8e8e93,#636366);border:1px solid rgba(0,0,0,.25);box-sizing:border-box;';
            return ph;
        }

        function slotFor(card) {
            var slot = card.querySelector(SLOT);
            if (slot) { return slot; }
            var heading = card.querySelector('h3');
            if (!heading || !heading.parentElement || !heading.parentElement.parentElement) { return null; }
            var content = heading.parentElement;
            slot = document.createElement('div');
            slot.className = 'ms-2 drop-shadow-1xl shrink-0';
            content.parentElement.insertBefore(slot, content);
            return slot;
        }

        function requestIcon(slot, key, name) {
            if (slot.__tfIconRequested) { return; }
            slot.__tfIconRequested = true;
            if (!window.webkit || !window.webkit.messageHandlers || !window.webkit.messageHandlers.tfIconFallback) { return; }
            window.webkit.messageHandlers.tfIconFallback.postMessage({ key: key, name: name });
        }

        function showPlaceholder(slot, name) {
            if (slot.querySelector('.' + PH_CLASS)) { return; }
            var img = slot.querySelector('img');
            if (img) { img.style.display = 'none'; }
            slot.appendChild(makePlaceholder(name));
        }

        function decorate(card) {
            var key = keyFor(card);
            if (!key) { return; }
            var name = nameFor(card);
            var slot = slotFor(card);
            if (!slot) { return; }
            slot.setAttribute('data-tf-icon-key', key);
            var img = slot.querySelector('img');
            if (!img) {
                showPlaceholder(slot, name);
                requestIcon(slot, key, name);
                return;
            }
            if (!img.__tfIconBound) {
                img.__tfIconBound = true;
                img.addEventListener('error', function () {
                    showPlaceholder(slot, name);
                    requestIcon(slot, key, name);
                });
            }
        }

        function scan() {
            var cards = document.querySelectorAll(CARD);
            for (var i = 0; i < cards.length; i++) { decorate(cards[i]); }
        }

        window.__tfIconResolved = function (key, url) {
            if (!url) { return; }
            var slot = document.querySelector('[data-tf-icon-key="' + key + '"]');
            if (!slot) { return; }
            var ph = slot.querySelector('.' + PH_CLASS);
            if (ph) { ph.remove(); }
            var img = slot.querySelector('img');
            if (!img) {
                img = document.createElement('img');
                img.className = IMG_CLASS;
                img.setAttribute('width', '57');
                img.setAttribute('height', '57');
                slot.appendChild(img);
            }
            img.style.display = '';
            if (!img.__tfIconResolvedBound) {
                img.__tfIconResolvedBound = true;
                img.addEventListener('error', function () {
                    img.style.display = 'none';
                    var card = slot.closest(CARD);
                    showPlaceholder(slot, card ? nameFor(card) : '');
                });
            }
            img.src = url;
        };

        window.__tfIconScan = scan;

        var timer = null;
        function schedule() {
            if (timer) { clearTimeout(timer); }
            timer = setTimeout(scan, 150);
        }

        if (document.readyState === 'loading') {
            document.addEventListener('DOMContentLoaded', schedule);
        } else {
            schedule();
        }
        window.addEventListener('load', schedule);
        new MutationObserver(schedule).observe(document.documentElement, { childList: true, subtree: true });
    })();
    """
}
