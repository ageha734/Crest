using CrestCore.Application;
using CrestCore.Contracts;

using Xunit;

namespace CrestCore.Tests;

/// Where another browser's saved passwords go: the Space each belongs with,
/// counted for the review, and the destination each goes to once the review
/// is imported, skipping Spaces that are gone or locked.
public sealed partial class BrowserContractsTests {
    [Fact]
    public void ImportedPasswordsGoWhereTheirSpacesGoExceptToGoneOrLockedSpaces() {
        var session = GuardedSession(withOpenSecondSpace: true);
        // Spaces the person made, which an import may join.
        session.AsObject().Remove("disposableSeedMarker");
        using var device = new TestDevice(session);
        var window = device.Showing(session);
        var (locked, open) = (device.Authority.Current.Spaces[0], device.Authority.Current.Spaces[1]);
        var work = ImportedSpace("Work", ImportedTab("https://mail.example/"));
        var home = ImportedSpace("Home", ImportedTab("https://bank.example/"));
        var reading = ImportedSpace("Reading", ImportedTab("https://news.example/"));
        var imported = ReadSpaces(work, home, reading);
        ImportProfileSpaces[] profiles = [new("work-profile", [imported[0].Id]), new("home-profile", [imported[1].Id]),
            new("reading-profile", [imported[2].Id])];
        ImportPasswordSource[] passwords = [new("work-profile", "site.example"), new("home-profile", "other.example"),
            new("reading-profile", "news.example"), new("elsewhere-profile", "BANK.example"),
            new("elsewhere-profile", "unknown.example")];
        device.Send(new StartSetup(device.Workspace, SetupEntry.ImportBrowser));
        device.Send(new OfferImportSources([ImportSource.Chrome]));
        device.Send(new ToggleImportSource(ImportSource.Chrome));
        device.Send(new ContinueImport());

        // Chrome's Spaces are its profiles: a password goes to its own
        // profile's Space and to no other, even one holding its site.
        var review = Flowing(device.Send(new ReviewImport(ImportSource.Chrome, imported, passwords, profiles))).Review!;
        Assert.Equal([1, 1, 1], review.Spaces.Select(space => space.PasswordCount));
        Assert.Equal(locked.Id, review.Spaces[2].DestinationId);
        device.Send(new ChooseImportDestination(SpaceId(home), open.Id));

        ImportPasswordRoutes Routes() => device.Query(new ImportPasswordDestinations(device.Workspace, passwords));
        // Work comes in new, and is not in the workspace until the review is imported.
        Assert.Equal([[], [open.Id], [], [], []], Routes().Routes.Select(route => route.SpaceIds));
        TestGrants.Unlock(device.Send, device.Workspace, locked.Id);
        Assert.Equal([locked.Id], Routes().Routes[2].SpaceIds);
        var deleting = Guid.NewGuid();
        device.Send(new BeginDeletingSpace(device.Workspace, window, open.Id, deleting));
        device.Send(new DeleteProfileData(Guid.NewGuid(), open.ProfileId, Ephemeral: false));
        device.Send(new FinishDeletingSpace(device.Workspace, window, open.Id, deleting));
        Assert.Equal([[], [], [locked.Id], [], []], Routes().Routes.Select(route => route.SpaceIds));

        Assert.IsType<NoSetup>(Assert.Throws<Rejected>(() =>
            device.Query(new ImportPasswordDestinations(device.Attach(session, WorkspaceKind.Private), passwords))).Rejection);
    }

    [Fact]
    public void APasswordWhoseSpaceLeavesItsPasswordsOutGoesNowhereElse() {
        var session = GuardedSession(withOpenSecondSpace: true);
        session.AsObject().Remove("disposableSeedMarker");
        using var device = new TestDevice(session);
        var spaces = ReadSpaces(ImportedSpace("Work", ImportedTab("https://mail.example/")),
            ImportedSpace("Home", ImportedTab("https://bank.example/")));
        ImportProfileSpaces[] profiles = [new("work-profile", [spaces[0].Id]), new("home-profile", [spaces[1].Id])];
        ImportPasswordSource[] passwords = [new("home-profile", "bank.example"), new("work-profile", "mail.example")];
        device.Send(new StartSetup(device.Workspace, SetupEntry.ImportBrowser));
        device.Send(new OfferImportSources([ImportSource.Chrome]));
        device.Send(new ToggleImportSource(ImportSource.Chrome));
        device.Send(new ContinueImport());
        device.Send(new ReviewImport(ImportSource.Chrome, spaces, passwords, profiles));
        var open = device.Authority.Current.Spaces[1];
        device.Send(new ChooseImportDestination(spaces[0].Id, open.Id));

        // Home leaves its passwords out, so its password is not imported
        // into Work, the one Space still bringing passwords.
        device.Send(new IncludeImportPasswords(spaces[1].Id, Included: false));
        Assert.Equal([[], [open.Id]],
            device.Query(new ImportPasswordDestinations(device.Workspace, passwords)).Routes.Select(route => route.SpaceIds));

        // Arc's Spaces are its own: a password goes to each Space holding its
        // site, a subdomain of it or a domain it is a subdomain of, within
        // the stable source profile that produced those Spaces.
        var arc = ReadSpaces(ImportedSpace("Mail", ImportedTab("https://mail.example.com/")),
            ImportedSpace("Root", ImportedTab("https://example.com/")));
        var arcProfiles = ImportSource.Arc.ProfileIds([new("arc-profile", [.. arc.Select(space => space.Id)])], arc);
        var counts = ImportSource.Arc.PasswordCounts(
            [new("arc-profile", "example.com"), new("arc-profile", "accounts.example.com"),
                new("arc-profile", "notexample.com")], arc, arcProfiles);
        Assert.Equal((1, 2), (counts.GetValueOrDefault(arc[0].Id), counts.GetValueOrDefault(arc[1].Id)));
    }

    [Fact]
    public void PasswordProfilesIgnoreDisplayNamesAndAmbiguousProvenance() {
        var spaces = ReadSpaces(
            ImportedSpace("Same", ImportedTab("https://first.example/")),
            ImportedSpace("Same", ImportedTab("https://second.example/")),
            ImportedSpace("Third", ImportedTab("https://third.example/")),
            ImportedSpace("Fourth", ImportedTab("https://fourth.example/")));
        ImportProfileSpaces[] provenance = [
            new("first-profile", [spaces[0].Id]),
            new("second-profile", [spaces[1].Id]),
            new("duplicate-profile", [spaces[2].Id]),
            new("duplicate-profile", [spaces[3].Id])
        ];

        var profiles = ImportSource.Chrome.ProfileIds(provenance, spaces);
        var counts = ImportSource.Chrome.PasswordCounts([
            new("first-profile", "second.example"),
            new("second-profile", "first.example"),
            new("missing-profile", "first.example"),
            new("duplicate-profile", "third.example")
        ], spaces, profiles);

        Assert.Equal(2, profiles.Count);
        Assert.Equal(1, counts.GetValueOrDefault(spaces[0].Id));
        Assert.Equal(1, counts.GetValueOrDefault(spaces[1].Id));
        Assert.False(counts.ContainsKey(spaces[2].Id));
        Assert.False(counts.ContainsKey(spaces[3].Id));
    }
}
