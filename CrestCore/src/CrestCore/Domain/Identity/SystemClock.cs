namespace CrestCore.Domain;

public sealed class SystemClock : IClock {
    #region Variables

    public DateTimeOffset Now => DateTimeOffset.UtcNow;

    #endregion

    #region Actions - Timers

    public IDisposable After(TimeSpan delay, Action elapsed) =>
        TimeProvider.System.CreateTimer(_ => elapsed(), null, delay, Timeout.InfiniteTimeSpan);

    #endregion
}
