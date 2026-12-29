using System;
using System.IO;
using System.Security.Cryptography;
using System.Text;

internal static class AskPass
{
    private static int Main(string[] args)
    {
        if (args.Length == 4 && args[0] == "record-host-key")
        {
            if (args[1] != "HOSTNAME") return 0;
            string destination = Environment.GetEnvironmentVariable("POWERREMOTE_HOST_KEY_PROBE");
            if (String.IsNullOrEmpty(destination)) return 1;

            // Leave stdout empty so OpenSSH's strict verification rejects the observed key before authentication.
            File.WriteAllText(destination, args[2] + " " + args[3]);
            return 0;
        }

        if (args.Length != 1 || !String.IsNullOrEmpty(Environment.GetEnvironmentVariable("SSH_ASKPASS_PROMPT")))
        {
            return 1;
        }

        string prompt = args[0].TrimEnd();
        bool validPrompt = Environment.GetEnvironmentVariable("POWERREMOTE_ASKPASS_KEY") == "1"
            ? prompt.StartsWith("Enter passphrase for key '", StringComparison.Ordinal)
                && prompt.EndsWith("':", StringComparison.Ordinal)
            : prompt.EndsWith("'s password:", StringComparison.Ordinal);
        if (!validPrompt) return 1;

        string protectedPassword = Environment.GetEnvironmentVariable("POWERREMOTE_ASKPASS_DPAPI");
        if (String.IsNullOrEmpty(protectedPassword))
        {
            return 1;
        }

        byte[] password = null;
        byte[] utf8 = null;
        try
        {
            byte[] ciphertext = new byte[protectedPassword.Length / 2];
            for (int i = 0; i < ciphertext.Length; i++)
            {
                ciphertext[i] = Convert.ToByte(protectedPassword.Substring(2 * i, 2), 16);
            }

            password = ProtectedData.Unprotect(ciphertext, null, DataProtectionScope.CurrentUser);
            utf8 = Encoding.Convert(Encoding.Unicode, new UTF8Encoding(false, true), password);
            if (Array.IndexOf(utf8, (byte)0) >= 0 || Array.IndexOf(utf8, (byte)10) >= 0
                || Array.IndexOf(utf8, (byte)13) >= 0)
            {
                return 1;
            }

            using (Stream output = Console.OpenStandardOutput())
            {
                output.Write(utf8, 0, utf8.Length);
                output.WriteByte(10);
            }
            return 0;
        }
        catch (Exception)
        {
            return 1;
        }
        finally
        {
            if (password != null) Array.Clear(password, 0, password.Length);
            if (utf8 != null) Array.Clear(utf8, 0, utf8.Length);
        }
    }
}
