namespace CrestCore.Domain;

/// The time, and work that waits for some of it to pass.
public interface IClock {
    #region Variables

    DateTimeOffset Now { get; }

    #endregion

    #region Actions - Timers

    /// Runs `elapsed` once `delay` passes, on a thread of the clock's own,
    /// unless the timer this returns is disposed first. The caller keeps the
    /// timer while it waits.
    IDisposable After(TimeSpan delay, Action elapsed);

    #endregion
}
