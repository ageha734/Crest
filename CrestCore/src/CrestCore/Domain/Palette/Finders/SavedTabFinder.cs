using CrestCore.Contracts;

namespace CrestCore.Domain;

/// The Space's pinned and saved tabs that match, by their saved address,
/// ranked and matched as open tabs are, with being kept in place of being
/// open. One whose title, address or the site name its title ends with starts
/// with the text may lead.
internal sealed class SavedTabFinder : PaletteFinder {
    #region Variables

    protected override IReadOnlyList<PaletteSignal> Signals =>
        [PaletteSignal.Learned, PaletteSignal.Recency, PaletteSignal.Usage, PaletteSignal.Kept, PaletteSignal.Match];

    protected override bool MayLead => true;

    #endregion

    #region Actions - Finding

    internal override IEnumerable<PaletteCandidate> Find(PaletteContext context, PaletteSource source, PaletteQuery query,
        PaletteRankingInput question, bool narrowed) {
        if (context.Space is not { } space) yield break;
        var tabs = context.Tabs;
        FolderTree? tree = null;
        for (int i = 0; i < space.Tabs.Count; i++) {
            var tab = space.Tabs[i];
            if (!tab.Placement.IsDurable) continue;
            string? address = tab.SavedAddress ?? tab.Url;
            string? pageTitle = tab.DisplayTitle == tab.Title ? null : tab.Title;
            if (context.MatchPlace(query, tab.DisplayTitle, address, pageTitle,
                precomputedPlace: tabs?.SavedOrUrlPlace(i), hasPrecomputedPlace: tabs is not null) is not { } matched)
                continue;
            var row = PaletteRow.Of(tab.Placement.PaletteRow, tab.DisplayTitle, Subtitle(tab, tree ??= new FolderTree(space.Folders)),
                tab: tab.Id);
            var evidence = context.Evidence(query, row, tab.DisplayTitle, address, matched, tab.LastActivatedAt, isKept: true,
                pageTitle: pageTitle);
            yield return Scored(context, source, row, evidence, matched.Place, Matching(evidence));
        }
    }

    /// Where a saved tab lives and the site it belongs to.
    private static string Subtitle(TabState tab, FolderTree tree) {
        string host = PaletteContext.Host(tab.SavedAddress) ?? PaletteContext.Host(tab.Url) ?? "";
        if (tab.FolderId is not { } folderId) return host;
        string path = tree.PathTitle(folderId);
        return host.Length == 0 ? path : $"{path} · {host}";
    }

    #endregion
}
