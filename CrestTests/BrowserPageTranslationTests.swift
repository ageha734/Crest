import WebKit
import XCTest

@testable import Crest

@MainActor
final class BrowserPageTranslationTests: XCTestCase {
    func testTranslationPreservesEditableContentAndWebsiteChangesOnRestore() async throws {
        let web = try await fixture()
        let capture = try await BrowserTranslationDocument(webView: web).capture(token: "first")
        XCTAssertTrue(capture.texts.contains("Hola mundo"))
        XCTAssertTrue(capture.texts.contains("Enviar"))
        XCTAssertFalse(capture.texts.contains("secret"))
        XCTAssertFalse(capture.texts.contains("no traducir"))
        let translated = capture.texts.enumerated().reversed().map {
            BrowserTranslationDocument.Update(index: $0.offset, text: "Translated " + $0.element)
        }
        _ = try await BrowserTranslationDocument(webView: web).apply(translated, token: "first")
        let heading = try await web.evaluateJavaScript("document.querySelector('h1').textContent") as? String
        XCTAssertEqual(heading, "Translated Hola mundo", "Streamed responses can arrive out of document order.")
        _ = try await web.evaluateJavaScript(
            "document.querySelector('input').value='edited'; document.querySelector('#live').firstChild.data='Site update';"
        )
        try await BrowserTranslationDocument(webView: web).restore(token: "first")
        let values =
            try await web.evaluateJavaScript(
                "[document.querySelector('h1').textContent,document.querySelector('input').value,document.querySelector('#live').textContent,document.querySelector('a').getAttribute('href')]"
            ) as? [String]
        XCTAssertEqual(values, ["Hola mundo", "edited", "Site update", "#next"])
    }

    func testNewTextIsTranslatedWithoutOverwritingALaterSiteEdit() async throws {
        let web = try await fixture()
        let document = BrowserTranslationDocument(webView: web)
        _ = try await document.capture(token: "page")
        _ = try await web.evaluateJavaScript(
            "document.body.insertAdjacentHTML('beforeend', '<p id=late>Nuevo</p><textarea>private</textarea>')"
        )
        let capture = try await document.captureChanges(token: "page", watcher: "first")
        XCTAssertEqual(capture.texts, ["Nuevo"])

        // The host can disappear between capture and delivery. Only its replacement may write.
        await document.stopWaiting(token: "page", watcher: "first")
        let resumed = try await document.captureChanges(token: "page", watcher: "next")
        XCTAssertEqual(resumed.texts, capture.texts)
        let update = [BrowserTranslationDocument.Update(index: 0, text: "New")]
        let stale = try await document.apply(update, token: "page", watcher: "first")
        XCTAssertEqual(stale, 0)
        let applied = try await document.apply(update, token: "page", watcher: "next")
        XCTAssertEqual(applied, 1)
        _ = try await web.evaluateJavaScript("document.querySelector('#late').firstChild.data = 'Site edit'")
        try await document.restore(token: "page")
        let restored = try await web.evaluateJavaScript("document.querySelector('#late').textContent") as? String
        XCTAssertEqual(restored, "Site edit")
    }

    private func fixture() async throws -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 800, height: 600), configuration: configuration)
        web.loadHTMLString(
            """
            <html lang="es"><body><h1>Hola mundo</h1><p id="live">Noticias nuevas</p>
            <a href="#next">Continuar</a><label>Nombre<input value="secret"></label>
            <textarea>secret</textarea><div contenteditable>secret</div><button>Enviar</button>
            <p translate="no">no traducir</p><p hidden>secret</p><script>const secret = 'secret';</script>
            </body></html>
            """, baseURL: URL(string: "https://translation.crest.test"))
        try await waitForLoad(web)
        return web
    }

    private func waitForLoad(_ web: WKWebView) async throws {
        for _ in 0..<100 {
            if !web.isLoading, (try? await web.evaluateJavaScript("document.readyState")) as? String == "complete" {
                return
            }
            try await Task.sleep(for: .milliseconds(30))
        }
        XCTFail("Translation fixture did not load")
    }
}
