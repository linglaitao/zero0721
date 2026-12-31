import SwiftUI
import WebKit

/// Keep verification and cookies inside the user's visible WebKit session.
@MainActor
final class TouchBrowser {
    static let shared = TouchBrowser()
    private(set) var browser: WKWebView?
    private var verified = false

    func open() -> WKWebView {
        let view = browser ?? WKWebView()
        browser = view
        if let url = URL(string: "https://www.touchgal.pro/") {
            view.load(URLRequest(url: url))
        }
        return view
    }

    func useBrowser() {
        verified = browser?.url?.host == "www.touchgal.pro"
    }

    func request(path: String, body: Data?) async throws -> String? {
        guard verified, let browser, browser.url?.scheme == "https", browser.url?.host == "www.touchgal.pro"
        else { return nil }
        do {
            let script = """
            if (location.origin !== 'https://www.touchgal.pro') return null;
            const response = await fetch(path, {
                mode: 'same-origin', credentials: 'same-origin',
                method: payload ? 'POST' : 'GET', signal: AbortSignal.timeout(15000),
                headers: {'Accept':'application/json','Content-Type':'application/json'},
                body: payload || undefined
            });
            if (!response.ok || !response.headers.get('content-type')?.includes('json')) return null;
            const text = await response.text();
            return text.length <= 4000000 ? text : null;
            """
            let result = try await browser.callAsyncJavaScript(script, arguments: [
                "path": path, "payload": body.map { String(decoding: $0, as: UTF8.self) } ?? ""
            ], in: nil, contentWorld: .defaultClient)
            guard let response = result as? String else { throw URLError(.userAuthenticationRequired) }
            return response
        } catch {
            try Task.checkCancellation()
            throw AppIssue("TouchGal · 会话不可用，请打开原站重新验证")
        }
    }
}

private struct TouchPage: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView { TouchBrowser.shared.open() }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

struct TouchVerification: View {
    @Environment(\.dismiss) private var dismiss
    let retry: () -> Void
    var body: some View {
        NavigationStack {
            TouchPage()
                .navigationTitle("TouchGal 原站验证")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("验证后重试") {
                            TouchBrowser.shared.useBrowser()
                            dismiss()
                            retry()
                        }
                    }
                }
        }
    }
}
