import QuickLook
import XCTest
import WebKit
@testable import DeepseekChat

/// All JavaScript runs in the installed app's WKWebView. The only mocked boundary is the network.
@MainActor
final class ChatTests: XCTestCase {
    // A dedicated WebKit profile keeps simulator fixtures out of the app's normal history.
    private let storeID = UUID(uuidString: "A4276DDD-C828-4DC9-A990-161505C28291")!
    private var controller: ChatViewController!

    override func tearDown() async throws {
        if let store = controller?.webView.configuration.websiteDataStore {
            await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
        }
        controller = nil
        try await super.tearDown()
    }

    private var web: WKWebView { controller.webView }

    private func js(_ body: String, _ arguments: [String: Any] = [:]) async throws -> Any? {
        try await web.callAsyncJavaScript(body, arguments: arguments, in: nil, contentWorld: .page)
    }

    private func waitFor(_ expression: String) async throws {
        for _ in 0..<100 {
            if (try? await js("return Boolean(" + expression + ")")) as? Bool == true { return }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        let page = try? await js("return document.body.innerText.slice(-1400)")
        print("Unsatisfied condition:", expression, "Page:", page ?? "(unavailable)")
        throw NSError(domain: "ChatTests", code: 1, userInfo: [
            NSLocalizedDescriptionKey: "Timed out waiting for \(expression). Page: \(String(describing: page))"
        ])
    }

    private func importFile(_ data: Data) async throws {
        _ = try await js("""
            const input = document.querySelector('input[accept*="zip"]');
            const transfer = new DataTransfer();
            const bytes = Uint8Array.from(atob(encoded), c => c.charCodeAt(0));
            transfer.items.add(new File([bytes], 'sample.zip', {type:'application/zip'}));
            input.files = transfer.files;
            input.dispatchEvent(new Event('change', {bubbles:true}));
            """, ["encoded": data.base64EncodedString()])
        try await waitFor("Array.from(document.querySelectorAll('button')).some(b => b.textContent.trim() === 'Import')")
        _ = try await js("Array.from(document.querySelectorAll('button')).find(b => b.textContent.trim() === 'Import').click()")
    }

    func testHistoryAndChat() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        // The fixture must never replace a user's real IndexedDB or API key, even on a development device.
        let testWindow = UIWindow(windowScene: scene)
        controller = ChatViewController(dataStore: WKWebsiteDataStore(forIdentifier: storeID))
        testWindow.rootViewController = controller
        testWindow.makeKeyAndVisible()
        defer {
            testWindow.isHidden = true
            testWindow.rootViewController = nil
        }
        try await waitFor("window.__dsAppMounted")
        _ = try await js("localStorage.setItem('chat-demo:locale','en-US'); localStorage.removeItem('chat-demo:api-key')")
        _ = try await js("window.beforeChatTestReload = true")
        web.reload()
        try await waitFor("!window.beforeChatTestReload && window.__dsAppMounted")
        try await waitFor("document.querySelector('input[accept*=zip]') && document.documentElement.lang === 'en-US'")
        let mobile = try await js("return matchMedia('(max-width: 767px)').matches") as? Bool
        XCTAssertEqual(mobile, UIDevice.current.userInterfaceIdiom == .phone)
        let hasSearch = try await js("return !!document.querySelector('button[aria-label=Search]')")
        XCTAssertEqual(hasSearch as? Bool, true)
        let fixture = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "history-v3", withExtension: "zip"))
        try await importFile(Data(contentsOf: fixture))
        try await waitFor("document.body.innerText.includes('Imported 1 chat')")
        _ = try await js("Array.from(document.querySelectorAll('button')).find(b => b.textContent.trim() === 'Download').click()")
        for _ in 0..<100 where !(controller.presentedViewController is UIDocumentPickerViewController) {
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        let picker = try XCTUnwrap(controller.presentedViewController as? UIDocumentPickerViewController)
        let archiveURL = try XCTUnwrap(controller.exporter.fileURL)
        let exported = try Data(contentsOf: archiveURL)
        XCTAssertGreaterThan(exported.count, 1_048_576)
        // The writer uses STORE. Check both branches, thinking, and the selected message in the JSON.
        for token in ["Selected answer", "Alternative answer", "思考", "\"export_format_version\":3", "sample.png"] {
            XCTAssertNotNil(exported.range(of: Data(token.utf8)), token)
        }
        picker.dismiss(animated: false)
        controller.exporter.documentPickerWasCancelled(picker)
        try await waitFor("document.body.innerText.includes('Export cancelled')")
        XCTAssertFalse(FileManager.default.fileExists(atPath: archiveURL.path))
        try await importFile(exported)
        try await waitFor("document.body.innerText.includes('Imported 1 chat')")
        try await importFile(Data("broken archive".utf8))
        try await waitFor("document.body.innerText.includes('File import failed')")
        let persisted = try await js("""
            const db = await new Promise((resolve, reject) => {
              const r = indexedDB.open('chat-demo'); r.onsuccess = () => resolve(r.result); r.onerror = reject;
            });
            const sessions = await new Promise(resolve => {
              const r = db.transaction('sessions').objectStore('sessions').getAll(); r.onsuccess = () => resolve(r.result);
            });
            const files = await new Promise(resolve => {
              const r = db.transaction('files').objectStore('files').getAll(); r.onsuccess = () => resolve(r.result);
            });
            db.close();
            const s = sessions[0], root = s.messages.find(m => m.id === s.rootMessageId);
            return sessions.length === 1 && s.messages.length === 3 && root.selectedChildId === '2' &&
              files.length === 1 && files[0].blob.size > 1048576;
            """) as? Bool
        XCTAssertEqual(persisted, true)
        _ = try await js("document.querySelector('button[aria-label=Close]').click()")
        if mobile == true {
            _ = try await js("document.querySelector('button[aria-label=\"Open sidebar\"]').click()")
        }
        let title = "Array.from(document.querySelectorAll('div')).find(e => e.childElementCount === 0 && e.textContent === 'Archive fixture')"
        try await waitFor(title)
        _ = try await js("(" + title + ").click()")
        try await waitFor("document.body.innerText.includes('Selected answer') && document.querySelector('img[alt=\"sample.png\"]')?.closest('a')")
        _ = try await js("document.querySelector('img[alt=\"sample.png\"]').closest('a').click()")
        for _ in 0..<100 where !(controller.presentedViewController is QLPreviewController) {
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        let preview = try XCTUnwrap(controller.presentedViewController as? QLPreviewController)
        XCTAssertEqual(controller.exporter.fileURL?.lastPathComponent, "sample.png")
        preview.dismiss(animated: false)
        controller.exporter.previewControllerDidDismiss(preview)

        // Reload the app with a test-only key, then send using the normal composer and SSE reader.
        _ = try await js("localStorage.setItem('chat-demo:api-key','fixture-key')")
        _ = try await js("window.beforeChatTestReload = true")
        web.reload()
        try await waitFor("!window.beforeChatTestReload && window.__dsAppMounted")
        try await waitFor("document.querySelector('textarea') && !document.querySelector('[role=dialog]')")
        _ = try await js("""
            window.fetch = async (url, init) => {
              if (!url.endsWith('/anthropic/v1/messages')) throw Error('Unexpected network request: ' + url);
              window.testRequest = JSON.parse(init.body);
              const events = [
                {type:'message_start',message:{}},
                {type:'content_block_start',index:0,content_block:{type:'text',text:''}},
                {type:'content_block_delta',index:0,delta:{type:'text_delta',text:'Reply from stream'}},
                {type:'content_block_delta',index:0,delta:{type:'citations_delta',
                  citation:{type:'web_search_result_location',url:'https://example.org/report',title:'Report'}}},
                {type:'content_block_stop',index:0}, {type:'message_stop'}
              ];
              const body = events.map(e => 'event: '+e.type+'\\ndata: '+JSON.stringify(e)+'\\n\\n').join('');
              return new Response(body,{headers:{'Content-Type':'text/event-stream'}});
            };
            document.querySelector('button[aria-label=Search]').click();
            const field = document.querySelector('textarea');
            Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype,'value').set.call(field,'Hello');
            field.dispatchEvent(new Event('input',{bubbles:true}));
            """)
        try await waitFor("document.querySelector('button[aria-label=Send]')?.getAttribute('aria-disabled') === 'false'")
        _ = try await js("document.querySelector('button[aria-label=Send]').click()")
        try await waitFor("document.body.innerText.includes('Reply from stream')")
        try await waitFor("document.querySelector('.ds-markdown-cite')?.textContent === '1'")
        let sent = try await js("""
            return window.testRequest.tools.map(t => t.name).join(',') === 'deepseek_read_url,deepseek_web_search'
                && window.testRequest.stream === true
            """) as? Bool
        XCTAssertEqual(sent, true)
    }
}
