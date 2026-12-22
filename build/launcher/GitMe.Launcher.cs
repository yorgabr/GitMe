// gitme.exe: the command the Winget package installs.
//
// It runs bin\gitme.ps1, found next to the real location of this file, in
// Windows PowerShell 5.1, passes the arguments on and returns the script's
// exit code. The Build task compiles it with the C# compiler that ships
// with the .NET Framework 4.x (C# 5), so no SDK is needed.
//
// Winget starts portable commands through a symbolic link in its Links
// folder; the real path of the executable is resolved so the script is
// found next to the package files, not next to the link.

using System;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using Microsoft.Win32.SafeHandles;

[assembly: System.Reflection.AssemblyTitle("GitMe launcher")]
[assembly: System.Reflection.AssemblyProduct("GitMe")]

internal static class Program
{
    private const uint FileFlagBackupSemantics = 0x02000000;
    private const uint OpenExisting = 3;
    private const uint ShareReadWriteDelete = 7;

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern SafeFileHandle CreateFileW(
        string fileName, uint desiredAccess, uint shareMode, IntPtr securityAttributes,
        uint creationDisposition, uint flagsAndAttributes, IntPtr templateFile);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern uint GetFinalPathNameByHandleW(
        SafeFileHandle file, StringBuilder filePath, uint filePathLength, uint flags);

    private static int Main(string[] args)
    {
        try
        {
            string executable = ResolveFinalPath(Process.GetCurrentProcess().MainModule.FileName);
            string root = Path.GetDirectoryName(executable);
            string shim = Path.Combine(Path.Combine(root, "bin"), "gitme.ps1");
            if (!File.Exists(shim))
            {
                Console.Error.WriteLine("gitme: cannot find " + shim);
                return 2;
            }

            string powershell = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe");
            StringBuilder commandLine = new StringBuilder("-NoProfile -NoLogo -ExecutionPolicy Bypass -File ");
            commandLine.Append(Quote(shim));
            foreach (string argument in args)
            {
                commandLine.Append(' ').Append(Quote(argument));
            }

            ProcessStartInfo start = new ProcessStartInfo(powershell, commandLine.ToString());
            start.UseShellExecute = false;
            using (Process child = Process.Start(start))
            {
                child.WaitForExit();
                return child.ExitCode;
            }
        }
        catch (Exception error)
        {
            Console.Error.WriteLine("gitme: " + error.Message);
            return 2;
        }
    }

    // Follows symbolic links; falls back to the path as given.
    private static string ResolveFinalPath(string path)
    {
        using (SafeFileHandle handle = CreateFileW(path, 0, ShareReadWriteDelete, IntPtr.Zero, OpenExisting, FileFlagBackupSemantics, IntPtr.Zero))
        {
            if (handle.IsInvalid)
            {
                return path;
            }

            StringBuilder buffer = new StringBuilder(1024);
            uint length = GetFinalPathNameByHandleW(handle, buffer, (uint)buffer.Capacity, 0);
            if (length == 0 || length >= buffer.Capacity)
            {
                return path;
            }

            string finalPath = buffer.ToString();
            if (finalPath.StartsWith(@"\\?\UNC\", StringComparison.Ordinal))
            {
                return @"\\" + finalPath.Substring(8);
            }
            if (finalPath.StartsWith(@"\\?\", StringComparison.Ordinal))
            {
                return finalPath.Substring(4);
            }
            return finalPath;
        }
    }

    // Quotes one argument by the rules CommandLineToArgvW reads back.
    private static string Quote(string argument)
    {
        if (argument.Length > 0 && argument.IndexOfAny(new char[] { ' ', '\t', '\n', '\v', '"' }) < 0)
        {
            return argument;
        }

        StringBuilder quoted = new StringBuilder("\"");
        int backslashes = 0;
        foreach (char character in argument)
        {
            if (character == '\\')
            {
                backslashes++;
                continue;
            }
            if (character == '"')
            {
                quoted.Append('\\', (backslashes * 2) + 1);
            }
            else
            {
                quoted.Append('\\', backslashes);
            }
            quoted.Append(character);
            backslashes = 0;
        }
        quoted.Append('\\', backslashes * 2);
        quoted.Append('"');
        return quoted.ToString();
    }
}
