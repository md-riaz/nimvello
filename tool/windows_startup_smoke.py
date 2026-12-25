#!/usr/bin/env python3
"""Checks how a built desktop_readiness.exe starts and quits on a real Windows
desktop.

    python tool/windows_startup_smoke.py <desktop_readiness.exe> [screenshot dir]

It launches the app the way a user, a login, and a second click do, and watches
the top-level windows of each process. The native unit tests cover the same
rules without Flutter; this covers them with the real engine and plugins.

It also quits the app and requires exit code 0, because a plugin that
unregisters a channel handler during engine teardown crashes it there. And it
sends the messages of a shutdown, without one, and reads on the next launch how
the session was recorded.
"""

import ctypes
import struct
import subprocess
import sys
import tempfile
import time
from ctypes import wintypes
from pathlib import Path

STARTUP = "NimvelloDesktopStartup"
MAIN = "FLUTTER_RUNNER_WIN32_WINDOW"

user32 = ctypes.WinDLL("user32", use_last_error=True)
gdi32 = ctypes.WinDLL("gdi32", use_last_error=True)
EnumProc = ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)
for function, result, arguments in (
    (user32.GetDC, wintypes.HDC, [wintypes.HWND]),
    (user32.ReleaseDC, ctypes.c_int, [wintypes.HWND, wintypes.HDC]),
    (user32.EnumWindows, wintypes.BOOL, [EnumProc, wintypes.LPARAM]),
    (user32.EnumChildWindows, wintypes.BOOL, [wintypes.HWND, EnumProc, wintypes.LPARAM]),
    (user32.IsWindowVisible, wintypes.BOOL, [wintypes.HWND]),
    (user32.GetWindowRect, wintypes.BOOL, [wintypes.HWND, ctypes.POINTER(wintypes.RECT)]),
    (user32.PostMessageW, wintypes.BOOL, [wintypes.HWND, wintypes.UINT, wintypes.WPARAM, wintypes.LPARAM]),
    (user32.SendMessageW, wintypes.LPARAM, [wintypes.HWND, wintypes.UINT, wintypes.WPARAM, wintypes.LPARAM]),
    (gdi32.CreateCompatibleDC, wintypes.HDC, [wintypes.HDC]),
    (gdi32.CreateCompatibleBitmap, wintypes.HBITMAP, [wintypes.HDC, ctypes.c_int, ctypes.c_int]),
    (gdi32.SelectObject, wintypes.HGDIOBJ, [wintypes.HDC, wintypes.HGDIOBJ]),
    (gdi32.BitBlt, wintypes.BOOL, [wintypes.HDC] + [ctypes.c_int] * 4 + [wintypes.HDC, ctypes.c_int, ctypes.c_int, wintypes.DWORD]),
    (gdi32.GetDIBits, ctypes.c_int, [wintypes.HDC, wintypes.HBITMAP, wintypes.UINT, wintypes.UINT, ctypes.c_void_p, ctypes.c_void_p, wintypes.UINT]),
    (gdi32.DeleteObject, wintypes.BOOL, [wintypes.HGDIOBJ]),
    (gdi32.DeleteDC, wintypes.BOOL, [wintypes.HDC]),
):
    function.restype = result
    function.argtypes = arguments

failures = []
screenshots = None


def expect(condition, what):
    print(f"  {'ok    ' if condition else 'FAILED'} {what}", flush=True)
    if not condition:
        failures.append(what)


def class_name(window):
    buffer = ctypes.create_unicode_buffer(256)
    user32.GetClassNameW(wintypes.HWND(window), buffer, 256)
    return buffer.value


def window_text(window):
    buffer = ctypes.create_unicode_buffer(512)
    user32.GetWindowTextW(wintypes.HWND(window), buffer, 512)
    return buffer.value


def visible_windows(pid):
    """The visible top-level windows of a process, by class name."""
    found = {}

    def visit(window, _):
        owner = wintypes.DWORD()
        user32.GetWindowThreadProcessId(wintypes.HWND(window), ctypes.byref(owner))
        if owner.value == pid and user32.IsWindowVisible(window):
            found[class_name(window)] = window
        return True

    user32.EnumWindows(EnumProc(visit), 0)
    return found


def visible_children(window):
    found = {}

    def visit(child, _):
        if user32.IsWindowVisible(child):
            found[window_text(child)] = child
        return True

    user32.EnumChildWindows(window, EnumProc(visit), 0)
    return found


def taskbar_buttons(name):
    """The taskbar buttons whose text contains name, as UI Automation sees them."""
    script = """
        Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
        $walker = [System.Windows.Automation.TreeWalker]::RawViewWalker
        $root = [System.Windows.Automation.AutomationElement]::RootElement
        $class = [System.Windows.Automation.AutomationElement]::ClassNameProperty
        $bar = $root.FindFirst('Children', (New-Object `
            System.Windows.Automation.PropertyCondition($class, 'Shell_TrayWnd')))
        $all = [System.Windows.Automation.Condition]::TrueCondition
        foreach ($item in $bar.FindAll('Descendants', $all)) {
            $parent = $walker.GetParent($item)
            $item.Current.ClassName + '|' + $parent.Current.ClassName + '|' + $item.Current.Name
        }
    """
    command = ["powershell", "-NoProfile", "-Command", script]
    found = subprocess.run(command, capture_output=True, text=True, timeout=60)
    lines = [line for line in found.stdout.splitlines() if name in line]
    if not lines:
        print(f"  taskbar: {found.stdout.splitlines()} {found.stderr[:300]}")
    return [line for line in lines if "TaskList" in line]


def capture(window, name):
    """Returns how many colors the window shows, and saves it as a picture."""
    rect = wintypes.RECT()
    user32.GetWindowRect(window, ctypes.byref(rect))
    left, top = max(rect.left, 0), max(rect.top, 0)
    width, height = rect.right - left, rect.bottom - top
    screen = user32.GetDC(None)
    memory = gdi32.CreateCompatibleDC(screen)
    bitmap = gdi32.CreateCompatibleBitmap(screen, width, height)
    previous = gdi32.SelectObject(memory, bitmap)
    gdi32.BitBlt(memory, 0, 0, width, height, screen, left, top, 0x00CC0020)
    gdi32.SelectObject(memory, previous)
    header = struct.pack("<IiiHHIIiiII", 40, width, height, 1, 32, 0, 0, 0, 0, 0, 0)
    info = ctypes.create_string_buffer(header, len(header))
    pixels = ctypes.create_string_buffer(width * height * 4)
    gdi32.GetDIBits(memory, bitmap, 0, height, pixels, info, 0)
    gdi32.DeleteObject(bitmap)
    gdi32.DeleteDC(memory)
    user32.ReleaseDC(None, screen)
    if screenshots:
        data = header + pixels.raw
        head = struct.pack("<2sIHHI", b"BM", 14 + len(data), 0, 0, 14 + len(header))
        (screenshots / f"{name}.bmp").write_bytes(head + data)
    return len(set(struct.unpack(f"<{width * height}I", pixels.raw)))


def wait_for(condition, seconds):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        value = condition()
        if value:
            return value
        time.sleep(0.01)
    return None


def diagnose(process, log):
    """Says where an app that did not quit is stuck."""
    print(f"  visible windows: {list(visible_windows(process.pid))}")
    print(f"  log: {log.read_text().splitlines() if log.exists() else None}")
    cdb = Path(r"C:\Program Files (x86)\Windows Kits\10\Debuggers\x64\cdb.exe")
    if not cdb.exists():
        print("  no cdb.exe, so no thread stacks")
        return
    # -pv looks without taking over, so the process stays as it is.
    command = [str(cdb), "-pv", "-p", str(process.pid), "-c", "~0 kn 100; qd"]
    try:
        found = subprocess.run(command, capture_output=True, text=True, timeout=120)
        # Thread 0 runs the message loop and the teardown.
        print(found.stdout[found.stdout.find(" # Child-SP") :][:30000])
    except subprocess.TimeoutExpired:
        print("  cdb did not answer")


class App:
    """One process of the app, ended at the end of a with block."""

    def __init__(self, exe, *arguments):
        self.started = time.monotonic()
        self.process = subprocess.Popen([exe, *arguments])

    def __enter__(self):
        return self

    def __exit__(self, *_):
        self.process.kill()
        self.process.wait()

    def shows(self, kind):
        return visible_windows(self.process.pid).get(kind)

    def wait_until_shows(self, kind, seconds):
        return wait_for(lambda: self.shows(kind), seconds)


def second_launch(exe):
    """Launches again. Returns the exit code and the windows it ever showed."""
    seen = set()
    with App(exe) as second:

        def ended():
            seen.update(visible_windows(second.process.pid))
            return second.process.poll() is not None

        wait_for(ended, 15)
        return second.process.poll(), seen


def normal(exe):
    print("a slow launch by the user, clicked twice")
    with App(exe, "--startup-delay=15") as app:
        startup = app.wait_until_shows(STARTUP, 5)
        print(f"  startup window after {(time.monotonic() - app.started) * 1000:.0f} ms")
        expect(startup, "the startup window shows")
        code, seen = second_launch(exe)
        expect(code == 0, f"the second launch exits with success (was {code})")
        expect(not seen, f"the second launch shows no window (saw {seen or 'none'})")
        time.sleep(1.5)
        expect(not app.shows(MAIN), "the main window waits for its first frame")
        startup = app.shows(STARTUP)
        expect(startup, "the startup window is still there")
        if startup:
            print(f"  it says: {[text for text in visible_children(startup) if text]}")
            capture(startup, "startup")
            # Windows names the button after the program, not after the window.
            buttons = taskbar_buttons("desktop_readiness")
            still_starting = not app.shows(MAIN)
            expect(buttons and still_starting, f"it has a taskbar button ({buttons})")
        window = app.wait_until_shows(MAIN, 30)
        print(f"  main window after {(time.monotonic() - app.started) * 1000:.0f} ms")
        expect(window, "the main window shows")
        if window:
            capture(window, "first_frame")
            time.sleep(1)
            colors = capture(window, "main")
            expect(colors > 20, f"the main window has content ({colors} colors)")
        expect(not app.shows(STARTUP), "the startup window is gone")

        # What the close button sends: WM_SYSCOMMAND with SC_CLOSE. A bare WM_CLOSE
        # is a forced close, which an app does not turn into hiding.
        user32.PostMessageW(window, 0x0112, 0xF060, 0)
        expect(wait_for(lambda: not app.shows(MAIN), 5), "closing hides the window")
        ended = wait_for(lambda: app.process.poll() is not None, 3)
        expect(not ended, f"the app stays in the tray (exit code {app.process.poll()})")
        if ended:
            return
        code, seen = second_launch(exe)
        expect(code == 0, f"another launch exits with success (was {code})")
        expect(not seen, f"another launch shows no window (saw {seen or 'none'})")
        expect(app.wait_until_shows(MAIN, 5), "it brings the window back")


def fast(exe):
    print("an ordinary launch")
    events = Path(tempfile.mkdtemp()) / "events.txt"
    with App(exe, f"--window-events={events}") as app:
        if app.wait_until_shows(STARTUP, 2):
            print(f"  startup window after {(time.monotonic() - app.started) * 1000:.0f} ms")
        expect(app.wait_until_shows(MAIN, 30), "the main window shows")
        print(f"  main window after {(time.monotonic() - app.started) * 1000:.0f} ms")
        expect(wait_for(lambda: not app.shows(STARTUP), 2), "only the main window stays")

        # nativeapi watches the thread of the first window it finds. It must not
        # find the startup window, or the app never hears of its main window.
        user32.PostMessageW(app.shows(MAIN), 0x0112, 0xF030, 0)  # SC_MAXIMIZE
        heard = wait_for(lambda: events.exists() and "maximized" in events.read_text(), 5)
        expect(heard, "Dart hears that the window was maximized")


def auto_start(exe):
    print("a launch at login")
    with App(exe, "--autostart") as app:
        seen = set()

        def watch():
            seen.update(visible_windows(app.process.pid))
            return False

        wait_for(watch, 10)
        expect(not seen & {MAIN, STARTUP}, f"it shows no window (saw {seen or 'none'})")
        expect(app.process.poll() is None, "it keeps running")
        code, _ = second_launch(exe)
        expect(code == 0, "a launch by the user exits with success")
        window = app.wait_until_shows(MAIN, 5)
        expect(window, "it shows the window of the first process")
        if window:
            time.sleep(1)
            colors = capture(window, "after_auto_start")
            expect(colors > 20, f"that window has content ({colors} colors)")


def failure(exe):
    print("a launch that fails in Dart")
    with App(exe, "--startup-failure") as app:

        def exit_button():
            startup = app.shows(STARTUP)
            return startup and visible_children(startup).get("Exit")

        button = wait_for(exit_button, 30)
        expect(button, "the startup window offers to exit")
        expect(not app.shows(MAIN), "there is no empty main window")
        if app.shows(STARTUP):
            capture(app.shows(STARTUP), "failure")
        if button:
            user32.PostMessageW(button, 0x00F5, 0, 0)  # BM_CLICK
            ended = wait_for(lambda: app.process.poll() is not None, 5)
            expect(ended, "Exit ends the process")


def quits(exe, through_dart):
    how = "NimvelloDesktop.quit()" if through_dart else "WM_CLOSE"
    print(f"quitting through {how}")
    log = Path(tempfile.mkdtemp()) / "exit.txt"

    def logged(line):
        return lambda: log.exists() and line in log.read_text().splitlines()

    arguments = [f"--exit-smoke={log}"] + (["--quit"] if through_dart else [])
    with App(exe, *arguments) as app:
        window = app.wait_until_shows(MAIN, 30)
        expect(window, "the main window shows")
        # An unpackaged app has no Store, so a working channel says unsupported.
        expect(wait_for(logged("check=unsupported"), 30), "the update check answers")
        expect("download=unsupported" in log.read_text().splitlines() if log.exists() else False,
               "the update download answers")
        if not window:
            return
        if not through_dart:
            user32.SendMessageW(window, 0x0218, 0x0004, 0)  # PBT_APMSUSPEND
            expect(wait_for(logged("suspending"), 5), "Dart hears of the suspend")
            user32.SendMessageW(window, 0x0218, 0x0012, 0)  # PBT_APMRESUMEAUTOMATIC
            expect(wait_for(logged("resumed"), 5), "Dart hears of the resume")
            # A bare WM_CLOSE is a forced close, so the app does not hide. It
            # quits in order instead, which the next launch reads.
            user32.PostMessageW(window, 0x0010, 0, 0)
        wait_for(lambda: app.process.poll() is not None, 30)
        code = app.process.poll()
        if code is None:
            diagnose(app.process, log)
        expect(code == 0, f"the app exits with success (exit code {code})")
    if not through_dart:
        expect(logged("closeRequested")(), "Dart hears of the close")

    log = Path(tempfile.mkdtemp()) / "next.txt"
    with App(exe, f"--exit-smoke={log}") as app:
        expect(wait_for(logged("check=unsupported"), 30), "the next launch starts")
        lines = log.read_text().splitlines() if log.exists() else []
        expect("previous=graceful,userQuit" in lines, f"it reads a user quit ({lines})")


def session_end(exe):
    print("shutdown messages")
    # Each launch reports what the steps on the one before it left behind.
    steps = (
        (None, "cancelled", "ungracefulUnknown,null"),
        ("cancelled", "shutdown", "ungracefulUnknown,null"),
        ("shutdown", "installer", "graceful,systemShutdown"),
        ("installer", None, "graceful,updateRestart"),
    )
    for before, step, previous in steps:
        log = Path(tempfile.mkdtemp()) / "session.txt"

        def logged(prefix):
            def find():
                lines = log.read_text().splitlines() if log.exists() else []
                return [line for line in lines if line.startswith(prefix)]

            return find

        with App(exe, f"--exit-smoke={log}") as app:
            window = app.wait_until_shows(MAIN, 30)
            expect(window, "the main window shows")
            expect(wait_for(logged("check="), 30), "the app has started")
            if before:
                found = logged("previous=")()
                expect(
                    found == [f"previous={previous}"],
                    f"after {before} the session reads {previous} (was {found})",
                )
            if not window or not step:
                continue
            time.sleep(1)
            started = time.monotonic()
            # WM_QUERYENDSESSION, then WM_ENDSESSION.
            flags = 0x1 if step == "installer" else 0  # ENDSESSION_CLOSEAPP
            expect(user32.SendMessageW(window, 0x0011, 0, flags), "it lets the session end")
            if step == "cancelled":
                time.sleep(2)
                expect(app.shows(MAIN), "a query alone neither hides nor quits")
                started = time.monotonic()
            user32.SendMessageW(window, 0x0016, int(step != "cancelled"), flags)
            took = time.monotonic() - started
            expect(took < 2, f"it does not delay the shutdown ({took:.2f} s)")
            # The block ends by killing the process at once, as the system may.


def main():
    global screenshots
    exe = str(Path(sys.argv[1]).resolve(strict=True))
    if len(sys.argv) > 2:
        screenshots = Path(sys.argv[2])
        screenshots.mkdir(parents=True, exist_ok=True)
    user32.SetProcessDPIAware()
    # Inherited by the app: a crash ends it with its exit code, without a dialog.
    ctypes.windll.kernel32.SetErrorMode(0x0001 | 0x0002)
    tray = user32.FindWindowW("Shell_TrayWnd", None)
    print(f"taskbar and tray: {'present' if tray else 'missing'}")
    for scenario in (normal, fast, auto_start, failure):
        scenario(exe)
    for through_dart in (False, True):
        quits(exe, through_dart)
    session_end(exe)
    print(f"{len(failures)} failed checks")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
