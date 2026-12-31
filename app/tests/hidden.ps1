# Runs a command on a desktop of its own that nobody sees, so that the windows of the
# checks do not come up over someone's work: hidden.ps1 node safety.mjs <blobnot.exe>
Add-Type @'
using System; using System.Runtime.InteropServices;
public class Hidden {
  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
  struct Start { public int size; public string reserved, desktop, title; public int x, y, w, h, cw, ch, fill, flags; public short show, more; public IntPtr rest, input, output, error; }
  [StructLayout(LayoutKind.Sequential)] struct Made { public IntPtr process, thread; public int id, threadId; }
  [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern IntPtr CreateDesktop(string name, IntPtr device, IntPtr mode, int flags, uint access, IntPtr security);
  [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool CreateProcess(string app, string line, IntPtr a, IntPtr b, bool inherit, uint flags, IntPtr env, string dir, ref Start start, out Made made);
  [DllImport("kernel32.dll")] static extern IntPtr GetStdHandle(int which);
  [DllImport("kernel32.dll")] static extern bool SetHandleInformation(IntPtr handle, int mask, int flags);
  [DllImport("kernel32.dll")] static extern uint WaitForSingleObject(IntPtr handle, uint wait);
  [DllImport("kernel32.dll")] static extern bool GetExitCodeProcess(IntPtr process, out int code);
  public static int Run(string line, string dir) {
    string name = "blobnot-checks-" + System.Diagnostics.Process.GetCurrentProcess().Id;
    if (CreateDesktop(name, IntPtr.Zero, IntPtr.Zero, 0, 0x10000000, IntPtr.Zero) == IntPtr.Zero) throw new System.ComponentModel.Win32Exception();
    var start = new Start { desktop = name, flags = 0x100, input = GetStdHandle(-10), output = GetStdHandle(-11), error = GetStdHandle(-12) };
    start.size = Marshal.SizeOf(start);
    foreach (var handle in new[] { start.input, start.output, start.error }) SetHandleInformation(handle, 1, 1);
    Made made;
    // 0x08000000: no console window either.
    if (!CreateProcess(null, line, IntPtr.Zero, IntPtr.Zero, true, 0x08000000, IntPtr.Zero, dir, ref start, out made)) throw new System.ComponentModel.Win32Exception();
    WaitForSingleObject(made.process, 0xFFFFFFFF);
    int code; GetExitCodeProcess(made.process, out code); return code;
  }
}
'@
exit [Hidden]::Run((($args | ForEach-Object { '"' + $_ + '"' }) -join ' '), (Get-Location).ProviderPath)
