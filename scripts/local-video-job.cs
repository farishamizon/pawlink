using System;
using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;

internal static class LocalVideoJob
{
    [StructLayout(LayoutKind.Sequential)]
    private struct BasicLimits
    {
        public long ProcessTime, JobTime;
        public uint Flags;
        public UIntPtr MinWorkingSet, MaxWorkingSet;
        public uint ActiveProcesses;
        public UIntPtr Affinity;
        public uint Priority, Scheduling;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct ExtendedLimits
    {
        public BasicLimits Basic;
        public ulong ReadOperations, WriteOperations, OtherOperations, ReadBytes, WriteBytes, OtherBytes;
        public UIntPtr ProcessMemory, JobMemory, PeakProcessMemory, PeakJobMemory;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct StartupInfo
    {
        public uint Size;
        public string Reserved, Desktop, Title;
        public uint X, Y, Width, Height, Columns, Rows, Fill, Flags;
        public ushort Show, ReservedSize;
        public IntPtr ReservedBytes, Input, Output, Error;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct ProcessInfo
    {
        public IntPtr Process, Thread;
        public uint ProcessId, ThreadId;
    }

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern IntPtr CreateJobObject(IntPtr attributes, IntPtr name);
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool SetInformationJobObject(IntPtr job, int type, ref ExtendedLimits limits, uint size);
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool AssignProcessToJobObject(IntPtr job, IntPtr process);
    [DllImport("kernel32.dll")]
    private static extern IntPtr GetCurrentProcess();
    [DllImport("kernel32.dll")]
    private static extern IntPtr GetStdHandle(int id);
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool DuplicateHandle(IntPtr sourceProcess, IntPtr source, IntPtr targetProcess,
        out IntPtr target, uint access, bool inherit, uint options);
    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    private static extern bool CreateProcess(string application, StringBuilder command, IntPtr processAttributes,
        IntPtr threadAttributes, bool inherit, uint creationFlags, IntPtr environment, string directory,
        ref StartupInfo startup, out ProcessInfo process);
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern uint ResumeThread(IntPtr thread);
    [DllImport("kernel32.dll")]
    private static extern uint WaitForSingleObject(IntPtr handle, uint milliseconds);
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool GetExitCodeProcess(IntPtr process, out uint exit);
    [DllImport("kernel32.dll")]
    private static extern bool TerminateProcess(IntPtr process, uint exit);
    [DllImport("kernel32.dll")]
    private static extern bool CloseHandle(IntPtr handle);

    private const uint ProcessTime = 0x2, ActiveProcessLimit = 0x8;
    private const uint JobMemoryLimit = 0x200, KillOnClose = 0x2000;

    private static IntPtr InheritedStream(int id)
    {
        var self = GetCurrentProcess();
        IntPtr stream;
        if (!DuplicateHandle(self, GetStdHandle(id), self, out stream, 0, true, 2))
            throw new Win32Exception(Marshal.GetLastWin32Error());
        return stream;
    }

    private static int Main(string[] args)
    {
        if (args.Length < 2 || (args[0] != "ffmpeg" && args[0] != "ffprobe")) return 125;
        var job = CreateJobObject(IntPtr.Zero, IntPtr.Zero);
        var startup = new StartupInfo();
        var child = new ProcessInfo();
        try
        {
            if (job == IntPtr.Zero) throw new Win32Exception(Marshal.GetLastWin32Error());
            var limits = new ExtendedLimits();
            limits.Basic.ProcessTime = TimeSpan.FromSeconds(18).Ticks;
            limits.Basic.ActiveProcesses = 1;
            limits.Basic.Flags = ProcessTime | ActiveProcessLimit | JobMemoryLimit | KillOnClose;
            limits.JobMemory = (UIntPtr)(512U * 1024U * 1024U);
            if (!SetInformationJobObject(job, 9, ref limits, (uint)Marshal.SizeOf(typeof(ExtendedLimits))))
                throw new Win32Exception(Marshal.GetLastWin32Error());

            // Start suspended. No decoder code runs before all limits apply.
            var binary = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, args[0] + ".exe");
            var command = new StringBuilder("\"" + binary + "\"");
            for (var i = 1; i < args.Length; i++)
            {
                // All arguments are server-generated; reject quoting ambiguity.
                if (args[i].Contains("\"") || args[i].EndsWith("\\")) return 125;
                command.Append(" \"").Append(args[i]).Append('"');
            }
            startup.Size = (uint)Marshal.SizeOf(typeof(StartupInfo));
            startup.Flags = 0x100;
            startup.Input = InheritedStream(-10);
            startup.Output = InheritedStream(-11);
            startup.Error = InheritedStream(-12);
            if (!CreateProcess(binary, command, IntPtr.Zero, IntPtr.Zero, true, 0x08000004,
                IntPtr.Zero, AppDomain.CurrentDomain.BaseDirectory, ref startup, out child) ||
                !AssignProcessToJobObject(job, child.Process) || ResumeThread(child.Thread) == uint.MaxValue)
                throw new Win32Exception(Marshal.GetLastWin32Error());
            if (WaitForSingleObject(child.Process, 23000) != 0) return 124;
            uint exit;
            return GetExitCodeProcess(child.Process, out exit) ? unchecked((int)exit) : 125;
        }
        catch (Exception error)
        {
            Console.Error.WriteLine("Video job unavailable: " + error.Message);
            return 125;
        }
        finally
        {
            if (child.Process != IntPtr.Zero)
            {
                TerminateProcess(child.Process, 124);
                CloseHandle(child.Process);
                CloseHandle(child.Thread);
            }
            foreach (var stream in new[] { startup.Input, startup.Output, startup.Error })
                if (stream != IntPtr.Zero) CloseHandle(stream);
            if (job != IntPtr.Zero) CloseHandle(job);
        }
    }
}
