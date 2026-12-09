import WebKit

/// A page WebKit's binding built ahead, before the core asks for one, so the
/// next page the core opens in its profile takes a web view whose process is
/// already running and loads without waiting for one to launch. It holds the
/// configuration the binding assembled for the profile, whose website data
/// store the page it serves must share; its content rules become that page's
/// when the page takes it.
@MainActor
struct WebKitReadyPage {
    // MARK: - Variables

    let profileID: UUID
    let isPrivate: Bool
    let contentRuleLists: [WKContentRuleList]
    let configuration: WKWebViewConfiguration
    let webView: WKWebView

    // MARK: - Actions - Serving

    /// Whether the page `creation` asks for browses where this page was built
    /// to: in the same profile's store, private or not.
    func serves(_ creation: CreatePage) -> Bool {
        serves(profile: creation.profileID, isPrivate: creation.isPrivate)
    }

    /// Whether a page of `profileID`, private when `isPrivate`, browses where
    /// this page was built to.
    func serves(profile profileID: UUID, isPrivate: Bool) -> Bool {
        self.profileID == profileID && self.isPrivate == isPrivate
    }

    // MARK: - Actions - Content rules

    /// This page applying `contentRuleLists` in place of the lists it was
    /// built with, which the rules compiling at launch, or a change of
    /// policy, may have replaced since.
    func applying(_ contentRuleLists: [WKContentRuleList]) -> WebKitReadyPage {
        guard contentRuleLists != self.contentRuleLists else { return self }
        let controller = configuration.userContentController
        for ruleList in self.contentRuleLists { controller.remove(ruleList) }
        for ruleList in contentRuleLists { controller.add(ruleList) }
        return WebKitReadyPage(
            profileID: profileID,
            isPrivate: isPrivate,
            contentRuleLists: contentRuleLists,
            configuration: configuration,
            webView: webView)
    }
}
