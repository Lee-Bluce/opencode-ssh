// opencode-ssh askpass helper for Windows OpenSSH.
//
// OpenSSH launches SSH_ASKPASS with no arguments and expects the secret on
// stdout. This helper never receives the password through argv or its own
// environment: it connects to an owner-only Named Pipe named by
// OPENCODE_SSH_ASKPASS_PIPE and copies a single line from it to stdout.
// The password therefore only travels through an ACL-restricted IPC channel.

using System;
using System.IO;
using System.IO.Pipes;
using System.Text;

internal static class Askpass
{
    private static int Main()
    {
        try
        {
            string name = Environment.GetEnvironmentVariable("OPENCODE_SSH_ASKPASS_PIPE");
            if (string.IsNullOrEmpty(name))
            {
                return 1;
            }

            using (var pipe = new NamedPipeClientStream(".", name, PipeDirection.In))
            {
                pipe.Connect(15000);
                using (var reader = new StreamReader(pipe, new UTF8Encoding(false)))
                {
                    string line = reader.ReadLine();
                    if (line == null)
                    {
                        return 1;
                    }
                    Stream stdout = Console.OpenStandardOutput();
                    byte[] bytes = new UTF8Encoding(false).GetBytes(line + "\n");
                    stdout.Write(bytes, 0, bytes.Length);
                    stdout.Flush();
                }
            }
            return 0;
        }
        catch
        {
            return 1;
        }
    }
}
