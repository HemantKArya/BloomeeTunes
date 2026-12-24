# Run after flutter build windows --release, with Bloomee closed.
# Exercises the same WM_QUIT path as window_manager.destroy() on Windows.
$ErrorActionPreference = 'Stop'
$exe = Resolve-Path "$PSScriptRoot/../build/windows/x64/runner/Release/bloomee.exe"
if (Get-Process -Name bloomee -ErrorAction SilentlyContinue) {
    throw 'Close the existing Bloomee session before running the shutdown test.'
}
if (-not ('BloomeeExitTest' -as [type])) {
    Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class BloomeeExitTest {
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern IntPtr FindWindow(string className, string title);
    [DllImport("user32.dll")]
    public static extern uint GetWindowThreadProcessId(IntPtr window, out uint pid);
    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool PostThreadMessageW(uint thread, uint message, UIntPtr w, IntPtr l);
}
"@
}
$app = Start-Process -FilePath $exe.Path -WorkingDirectory (Split-Path $exe.Path) -PassThru -WindowStyle Hidden
$startup = [Diagnostics.Stopwatch]::StartNew()
do {
    Start-Sleep -Milliseconds 100
    $app.Refresh()
    $window = [BloomeeExitTest]::FindWindow('FLUTTER_RUNNER_WIN32_WINDOW', 'Bloomee')
    if ($app.HasExited) { throw 'Test instance exited before showing its window.' }
    if ($startup.Elapsed.TotalSeconds -gt 30) { throw 'Timed out waiting for the runner window.' }
} until ($window -ne [IntPtr]::Zero)

# The runner creates its HWND before registering plugins. Wait for the UI
# thread to start pumping messages even when Windows hides the first frame.
if (-not $app.WaitForInputIdle(30000)) { throw 'Runner did not reach its message loop.' }
[uint32]$owner = 0
$thread = [BloomeeExitTest]::GetWindowThreadProcessId($window, [ref]$owner)
if ($owner -ne $app.Id) { throw 'Test window no longer belongs to the test process.' }
$timer = [Diagnostics.Stopwatch]::StartNew()
if (-not [BloomeeExitTest]::PostThreadMessageW($thread, 0x12, [UIntPtr]::Zero, [IntPtr]::Zero)) {
    throw 'Failed to post WM_QUIT.'
}
if (-not $app.WaitForExit(15000)) { throw 'Shutdown timed out.' }
if ($app.ExitCode -ne 0) { throw "Application crashed on exit ($($app.ExitCode))." }
"Clean exit in $($timer.ElapsedMilliseconds) ms"
