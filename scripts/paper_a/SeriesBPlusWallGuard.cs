using System;
using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Threading;

// This controller is outside the solver process. The monitor publishes its
// session only after AssignProcessToJobObject has succeeded.
public sealed class SeriesBPlusWallGuard : IDisposable
{
    private const int PollMilliseconds = 20;
    private const long SuspendDetectionMilliseconds = 50;
    private readonly object sync = new object();
    private readonly ManualResetEvent stopping = new ManualResetEvent(false);
    private readonly Thread watcher;
    private readonly long cutoffMilliseconds;
    private IntPtr job;
    private IntPtr powerRequest;
    private bool systemRequested;
    private bool executionRequested;
    private ulong startWallBefore;
    private ulong startWallAfter;
    private ulong startAwake;
    private bool attached;

    public long DeadlineMilliseconds { get; private set; }
    public long ReserveMilliseconds { get; private set; }
    public string StopReason { get; private set; }
    public int NativeError { get; private set; }
    public long? TerminationRequestedMilliseconds { get; private set; }
    public long? TreeEmptyMilliseconds { get; private set; }
    public long ObservedSleepMilliseconds { get; private set; }
    public long ElapsedMilliseconds { get { return Elapsed(InterruptTime()); } }
    public ulong ArmedBootMilliseconds { get { return startWallBefore; } }
    public byte InitialAcStatus { get; private set; }
    public bool ExecutionRequestAcquired { get { return executionRequested; } }
    public int ExecutionRequestError { get; private set; }
    public bool PowerRequestsReleased { get; private set; }
    public ulong? PeakJobCommitBytes { get; private set; }

    public SeriesBPlusWallGuard(long deadlineMs, long reserveMs) : this(deadlineMs, reserveMs, 0) { }

    public SeriesBPlusWallGuard(long deadlineMs, long reserveMs, long jobMemoryBytes)
        : this(deadlineMs, reserveMs, jobMemoryBytes, false) { }

    public SeriesBPlusWallGuard(long deadlineMs, long reserveMs, long jobMemoryBytes, bool signedT01Followup)
    {
        long wallCapMs = signedT01Followup ? 2100000 : 1800000;
        if (deadlineMs <= 0 || deadlineMs > wallCapMs || reserveMs <= 0 || reserveMs >= deadlineMs)
            throw new ArgumentOutOfRangeException("reserveMs", "Wall deadline or termination reserve exceeds its scope.");
        if (signedT01Followup && jobMemoryBytes <= 0)
            throw new ArgumentOutOfRangeException("jobMemoryBytes", "T01 followup requires a job commit limit.");
        DeadlineMilliseconds = deadlineMs;
        ReserveMilliseconds = reserveMs;
        cutoffMilliseconds = deadlineMs - reserveMs;
        watcher = new Thread(Watch) { IsBackground = true, Name = "B+ external wall guard" };
        try {
            job = CreateJobObject(IntPtr.Zero, null);
            Check(job != IntPtr.Zero, "CreateJobObject");
            var limits = new ExtendedLimitInformation();
            limits.BasicLimitInformation.LimitFlags = 0x2000; // KILL_ON_JOB_CLOSE, no breakaway
            if (jobMemoryBytes < 0) throw new ArgumentOutOfRangeException("jobMemoryBytes");
            if (jobMemoryBytes > 0) {
                limits.BasicLimitInformation.LimitFlags |= 0x200; // JOB_MEMORY commit limit
                limits.JobMemoryLimit = new UIntPtr((ulong)jobMemoryBytes);
            }
            Check(SetInformationJobObject(job, 9, ref limits, (uint)Marshal.SizeOf(limits)),
                "SetInformationJobObject");
            var reason = new ReasonContext { Flags = 1 };
            reason.Reason = Marshal.StringToHGlobalUni("Paper A measured run: inhibit idle sleep while the wall guard is armed");
            try {
                powerRequest = PowerCreateRequest(ref reason);
                Check(powerRequest != new IntPtr(-1), "PowerCreateRequest");
            } finally { Marshal.FreeHGlobal(reason.Reason); }
            Check(PowerSetRequest(powerRequest, 1), "PowerSetRequest(SystemRequired)");
            systemRequested = true;
            executionRequested = PowerSetRequest(powerRequest, 3);
            if (!executionRequested) ExecutionRequestError = Marshal.GetLastWin32Error();
            SystemPowerStatus power;
            Check(GetSystemPowerStatus(out power), "GetSystemPowerStatus");
            InitialAcStatus = power.AcLineStatus;
            if (InitialAcStatus != 1) throw new InvalidOperationException("The guarded run requires confirmed AC power.");
            ReadClocks(out startWallBefore, out startAwake, out startWallAfter);
            watcher.Start();
        } catch {
            Dispose();
            throw;
        }
    }

    public void Attach(Process process)
    {
        lock (sync) {
            CheckDeadline();
            if (StopReason != null || attached) throw new InvalidOperationException("The job cannot accept this process.");
            Check(AssignProcessToJobObject(job, process.Handle), "AssignProcessToJobObject");
            attached = true;
        }
    }

    public void Abort(string reason)
    {
        lock (sync) { StopJob(reason); }
    }

    public void Finish()
    {
        lock (sync) {
            RecordTreeEmpty();
            CheckDeadline();
            if (attached && !TreeEmptyMilliseconds.HasValue)
                StopJob("ROOT_EXIT_WITH_LIVE_JOB");
        }
        while (attached && ElapsedMilliseconds < DeadlineMilliseconds) {
            lock (sync) {
                RecordTreeEmpty();
                if (TreeEmptyMilliseconds.HasValue) break;
            }
            Thread.Sleep(PollMilliseconds);
        }
        stopping.Set();
        watcher.Join();
        var info = new ExtendedLimitInformation();
        if (job != IntPtr.Zero && ReadExtendedJobInformation(job, 9, ref info,
                (uint)Marshal.SizeOf(info), IntPtr.Zero))
            PeakJobCommitBytes = info.PeakJobMemory.ToUInt64();
    }

    private void Watch()
    {
        do {
            lock (sync) {
                try {
                    RecordTreeEmpty();
                    if (StopReason == null) CheckDeadline();
                } catch (Win32Exception error) {
                    NativeError = error.NativeErrorCode;
                    StopJob("WATCHDOG_API_ERROR");
                }
            }
        } while (!stopping.WaitOne(PollMilliseconds));
    }

    private void CheckDeadline()
    {
        if (StopReason != null || TreeEmptyMilliseconds.HasValue) return;
        ulong before, awake, after;
        ReadClocks(out before, out awake, out after);
        // Bracket the awake sample with both wall readings to exclude sampling skew.
        ulong wallLower = before > startWallAfter ? before - startWallAfter : 0;
        ulong awakeDelta = awake - startAwake;
        long sleep = wallLower > awakeDelta ? (long)(wallLower - awakeDelta) : 0;
        ObservedSleepMilliseconds = Math.Max(ObservedSleepMilliseconds, sleep);
        SystemPowerStatus power;
        Check(GetSystemPowerStatus(out power), "GetSystemPowerStatus");
        if (sleep >= SuspendDetectionMilliseconds) StopJob("SUSPEND_TIME_OBSERVED");
        else if (Elapsed(after) >= cutoffMilliseconds) StopJob("WALL_LIMIT_ABORT");
        else if (power.AcLineStatus != 1) StopJob("AC_POWER_LOST_OR_UNKNOWN");
    }

    private void StopJob(string reason)
    {
        if (StopReason != null) return;
        StopReason = reason;
        TerminationRequestedMilliseconds = ElapsedMilliseconds;
        if (!TerminateJobObject(job, 124)) {
            NativeError = Marshal.GetLastWin32Error();
            CloseHandle(job); // KILL_ON_JOB_CLOSE is the fallback.
            job = IntPtr.Zero;
        }
    }

    private void RecordTreeEmpty()
    {
        if (!attached || TreeEmptyMilliseconds.HasValue || job == IntPtr.Zero) return;
        BasicAccountingInformation accounting;
        Check(QueryInformationJobObject(job, 1, out accounting, (uint)Marshal.SizeOf(typeof(BasicAccountingInformation)),
            IntPtr.Zero), "QueryInformationJobObject");
        if (accounting.ActiveProcesses == 0) TreeEmptyMilliseconds = ElapsedMilliseconds;
    }

    public void Dispose()
    {
        stopping.Set();
        if (watcher.IsAlive) watcher.Join();
        if (job != IntPtr.Zero) { CloseHandle(job); job = IntPtr.Zero; }
        if (powerRequest != IntPtr.Zero && powerRequest != new IntPtr(-1)) {
            bool executionCleared = !executionRequested || PowerClearRequest(powerRequest, 3);
            bool systemCleared = !systemRequested || PowerClearRequest(powerRequest, 1);
            PowerRequestsReleased = CloseHandle(powerRequest) && executionCleared && systemCleared;
            powerRequest = IntPtr.Zero;
        }
        stopping.Dispose();
    }

    private long Elapsed(ulong wall) { return (long)(wall - startWallBefore); }
    private static ulong InterruptTime() { return GetTickCount64(); }
    private static void ReadClocks(out ulong before, out ulong awake, out ulong after)
    {
        before = InterruptTime();
        ulong awakeTicks;
        Check(QueryUnbiasedInterruptTime(out awakeTicks), "QueryUnbiasedInterruptTime");
        awake = awakeTicks / 10000;
        after = InterruptTime();
    }
    private static void Check(bool success, string operation)
    {
        if (!success) throw new Win32Exception(Marshal.GetLastWin32Error(), operation);
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct BasicLimitInformation {
        public long ProcessUserTime, JobUserTime;
        public uint LimitFlags;
        public UIntPtr MinWorkingSet, MaxWorkingSet;
        public uint ActiveProcessLimit;
        public UIntPtr Affinity;
        public uint PriorityClass, SchedulingClass;
    }
    [StructLayout(LayoutKind.Sequential)]
    private struct ExtendedLimitInformation {
        public BasicLimitInformation BasicLimitInformation;
        public ulong ReadOperations, WriteOperations, OtherOperations, ReadBytes, WriteBytes, OtherBytes;
        public UIntPtr ProcessMemoryLimit, JobMemoryLimit, PeakProcessMemory, PeakJobMemory;
    }
    [StructLayout(LayoutKind.Sequential)]
    private struct BasicAccountingInformation {
        public long UserTime, KernelTime, PeriodUserTime, PeriodKernelTime;
        public uint PageFaults, TotalProcesses, ActiveProcesses, TerminatedProcesses;
    }
    [StructLayout(LayoutKind.Sequential)]
    private struct ReasonContext {
        public uint Version, Flags;
        public IntPtr Reason;
        public uint LocalizedReasonId, ReasonStringCount;
        public IntPtr ReasonStrings;
    }
    [StructLayout(LayoutKind.Sequential)]
    private struct SystemPowerStatus {
        public byte AcLineStatus, BatteryFlag, BatteryPercent, SystemStatus;
        public uint BatteryLifeTime, BatteryFullLifeTime;
    }
    [DllImport("kernel32.dll")] private static extern ulong GetTickCount64();
    [DllImport("kernel32.dll", SetLastError = true)] private static extern bool QueryUnbiasedInterruptTime(out ulong value);
    [DllImport("kernel32.dll", SetLastError = true)] private static extern IntPtr CreateJobObject(IntPtr attributes, string name);
    [DllImport("kernel32.dll", SetLastError = true)] private static extern bool SetInformationJobObject(IntPtr job, int type, ref ExtendedLimitInformation data, uint length);
    [DllImport("kernel32.dll", SetLastError = true)] private static extern bool QueryInformationJobObject(IntPtr job, int type, out BasicAccountingInformation data, uint length, IntPtr returnedLength);
    [DllImport("kernel32.dll", EntryPoint = "QueryInformationJobObject", SetLastError = true)]
    private static extern bool ReadExtendedJobInformation(IntPtr job, int type, ref ExtendedLimitInformation data, uint length, IntPtr returnedLength);
    [DllImport("kernel32.dll", SetLastError = true)] private static extern bool AssignProcessToJobObject(IntPtr job, IntPtr process);
    [DllImport("kernel32.dll", SetLastError = true)] private static extern bool TerminateJobObject(IntPtr job, uint exitCode);
    [DllImport("kernel32.dll", SetLastError = true)] private static extern bool CloseHandle(IntPtr handle);
    [DllImport("kernel32.dll", SetLastError = true)] private static extern IntPtr PowerCreateRequest(ref ReasonContext context);
    [DllImport("kernel32.dll", SetLastError = true)] private static extern bool PowerSetRequest(IntPtr request, int type);
    [DllImport("kernel32.dll", SetLastError = true)] private static extern bool PowerClearRequest(IntPtr request, int type);
    [DllImport("kernel32.dll", SetLastError = true)] private static extern bool GetSystemPowerStatus(out SystemPowerStatus status);
}
