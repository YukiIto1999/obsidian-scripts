namespace NotesTools
{
    using System;
    using System.ComponentModel;
    using System.Diagnostics;
    using System.IO;

    internal static class ScriptTask
    {
        private static int Main(string[] args)
        {
            if (args.Length != 1) return 87; // ERROR_INVALID_PARAMETER
            string script = args[0];
            int result;
            try
            {
                result = Run(script);
            }
            catch (Win32Exception error)
            {
                result = error.NativeErrorCode;
            }

            if (result != 0)
            {
                // スクリプトの出力には秘密情報が含まれ得るので、実行結果だけを残す。
                string log = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "task-errors.log");
                string message = String.Format("{0:o} {1} exit={2}\r\n", DateTimeOffset.Now, script, result);
                try { File.AppendAllText(log, message); }
                catch (IOException) { return result; }
                catch (UnauthorizedAccessException) { return result; }
            }
            return result;
        }

        private static int Run(string script)
        {
            if (!File.Exists(script)) return 2; // ERROR_FILE_NOT_FOUND
            var start = new ProcessStartInfo {
                UseShellExecute = false,
                CreateNoWindow = true,
                RedirectStandardInput = true,
                WorkingDirectory = Path.GetDirectoryName(script)
            };
            switch (Path.GetExtension(script).ToLowerInvariant())
            {
                case ".cmd":
                    start.FileName = Path.Combine(Environment.SystemDirectory, "cmd.exe");
                    start.Arguments = "/d /v:off /s /c \"\"%NOTES_TASK_SCRIPT%\"\"";
                    start.EnvironmentVariables["NOTES_TASK_SCRIPT"] = script;
                    break;
                case ".ps1":
                    // Inheriting PowerShell 7's modules breaks ConvertTo-SecureString in Windows PowerShell 5.1.
                    start.EnvironmentVariables.Remove("PSModulePath");
                    start.FileName = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe");
                    start.Arguments = "-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File \"" + script + "\"";
                    break;
                default:
                    return 87;
            }

            using (Process child = Process.Start(start))
            {
                child.StandardInput.Close();
                child.WaitForExit();
                return child.ExitCode;
            }
        }
    }
}
