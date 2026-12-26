using CrestCore.Application;

namespace CrestCore.Contracts;

/// The frontmost open window over the persistent session showing `SpaceId`.
/// `WindowIds` are the platform's windows, frontmost first.
public sealed record FrontWindowShowing(Guid SpaceId, IReadOnlyList<Guid> WindowIds) : Query<ShownSpaceWindow> {
    #region Actions - Answering

    internal override ShownSpaceWindow Answer(CrestApp app) => new(app.Device.FrontWindowShowing(SpaceId, WindowIds));

    #endregion
}
