# Asks the window of a program to close, as its cross does. "MainWindowHandle" will not do:
# it may give a helper window of tao, which counts as visible too.
param([int]$id)
Add-Type @'
using System; using System.Text; using System.Runtime.InteropServices;
public class Closer {
  delegate bool Each(IntPtr window, IntPtr data);
  [DllImport("user32.dll")] static extern bool EnumWindows(Each each, IntPtr data);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr window, out int id);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr window, StringBuilder name, int size);
  [DllImport("user32.dll")] static extern bool PostMessage(IntPtr window, uint message, IntPtr a, IntPtr b);
  public static int Close(int id) {
    int count = 0;
    EnumWindows((window, data) => {
      int owner; GetWindowThreadProcessId(window, out owner);
      var name = new StringBuilder(100); GetClassName(window, name, 100);
      if (owner == id && name.ToString() == "Tauri Window" && PostMessage(window, 0x10, IntPtr.Zero, IntPtr.Zero)) count++;
      return true;
    }, IntPtr.Zero);
    return count;
  }
}
'@
if ([Closer]::Close($id) -ne 1) { throw "no window of $id" }
