// Test-only stand-in for ssh.exe. It does NOT speak SSH. It behaves like the
// remote `sh` our session host launches: it reads wrapper lines from stdin and
// replies with the framed end marker, so the persistent-shell protocol, the
// Named Pipe IPC, liveness checks and cleanup can be exercised without a
// reachable server. Never shipped with the tool.

using System;
using System.Text;

internal static class MockSsh
{
    private static string ExtractToken(string line)
    {
        const string begin = "__OCSSH_END_";
        int start = line.IndexOf(begin, StringComparison.Ordinal);
        if (start < 0) return null;
        start += begin.Length;
        int end = line.IndexOf("__", start, StringComparison.Ordinal);
        if (end < 0) return null;
        return line.Substring(start, end - start);
    }

    private static int Main()
    {
        if (Environment.GetEnvironmentVariable("MOCK_SSH_FAIL") == "1")
        {
            Console.Out.Write("Permission denied (publickey,password).\n");
            Console.Out.Flush();
            return 255;
        }

        string line;
        var stdout = Console.OpenStandardOutput();
        while ((line = Console.In.ReadLine()) != null)
        {
            string token = ExtractToken(line);
            if (token == null) continue;
            string marker = "__OCSSH_END_" + token + "__";
            byte[] reply = new UTF8Encoding(false).GetBytes(
                "\n" + marker + " 0 " + marker + "\n");
            stdout.Write(reply, 0, reply.Length);
            stdout.Flush();
        }
        return 0;
    }
}
