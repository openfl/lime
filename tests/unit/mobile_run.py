"""Run the unit tests on an Android emulator or an iOS simulator and exit with their result.

lime test on these targets installs and launches the application, then follows its log for good, so
a run never ends. This installs the build lime build made, launches it, prints its output as it
comes, and waits for utest's results line.

    lime build android -emulator -debug
    python mobile_run.py android

    lime build ios -simulator -release
    python mobile_run.py ios

The Android emulator must be running, with adb on the path. For iOS, the first available iPhone
simulator is booted, unless --device names one. An Android run that ends in a native crash is
symbolized with the NDK's ndk-stack, from --ndk, ANDROID_NDK_ROOT, ANDROID_NDK_HOME or the path.
"""

import argparse
import glob
import json
import os
import shutil
import subprocess
import sys
import threading
import time

HERE = os.path.dirname(os.path.abspath(__file__))
PACKAGE = "org.openfl.lime.tests"
# Where the emulator and the simulator are put, which GeolocationTest waits for: latitude, longitude and altitude
LOCATION = (51.5007, -0.1246, 12.0)


def newest(pattern):
    found = glob.glob(os.path.join(HERE, pattern), recursive=True)
    if not found:
        sys.exit("Nothing matches " + pattern + ": build the tests first")
    return max(found, key=os.path.getmtime)


def follow(command, timeout, stall, ended=None, stacks=None):
    """Prints what command writes, line by line, and returns utest's results line, or None.

    A run in which no test starts for `stall` seconds is stuck: TestMain names each test as it starts, and
    a test that blocks the main thread never reaches utest's own timeout. `stacks` then prints the
    application's threads, so the log shows where, and the run ends there rather than at `timeout`."""
    process = subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace")
    result = {"line": None, "test": None, "started": time.time()}

    def read():
        for line in process.stdout:
            sys.stdout.write(line)
            sys.stdout.flush()
            index = line.find("Running ")
            if index > -1:
                result["test"] = line[index + 8:].strip()
                result["started"] = time.time()
            index = line.find("results:")
            if index > -1 and result["line"] is None:
                # The report of each failure comes after this line, so the reading goes on a few seconds more
                result["line"] = line[index:].strip()
                result["reported"] = time.time()
                continue
            if result["line"] is not None and time.time() - result["reported"] > 5:
                return
            # SDL says so as the application's main function returns, as an uncaught exception makes it do, which
            # on Android leaves the process running with nothing to report
            if "Finished main function" in line:
                print("The application's main function ended before the run's report, in " + str(result["test"]), flush=True)
                return

    reader = threading.Thread(target=read, daemon=True)
    reader.start()
    began = time.time()

    while reader.is_alive() and time.time() - began < timeout:
        if result["line"] is not None and time.time() - result["reported"] > 10:
            break
        if ended is not None and ended():
            # Whatever the application wrote before it ended is still to come
            reader.join(10)
            break
        if result["line"] is None and time.time() - result["started"] > stall:
            print("No test has started for " + str(int(stall)) + " s, so the run is stuck in " + str(result["test"]), flush=True)
            if stacks is not None:
                try:
                    stacks()
                except Exception as error:
                    print("The application's threads could not be printed: " + str(error), flush=True)
            break
        reader.join(1)

    if process.poll() is None:
        process.kill()

    return result["line"]


def run_android(args):
    apk = newest("bin/android/**/outputs/apk/**/*.apk")
    print("Installing " + apk, flush=True)
    subprocess.check_call(["adb", "install", "-r", "-g", apk])
    # A full run's log is more than the default buffer holds, so the start of the report was lost
    subprocess.run(["adb", "logcat", "-G", "16M"])
    subprocess.check_call(["adb", "logcat", "-c"])
    # The location is switched on, as an emulator may start with it off, which leaves the GPS without a provider:
    # settings for Android 8 and older, cmd location for 11 and later
    subprocess.run(["adb", "shell", "settings", "put", "secure", "location_mode", "3"])
    subprocess.run(["adb", "shell", "cmd", "location", "set-location-enabled", "true"])
    # The emulator has a hardware keyboard, with which Android shows no keyboard on the screen, and the tests
    # check that text input shows one
    subprocess.run(["adb", "shell", "settings", "put", "secure", "show_ime_with_hard_keyboard", "1"])
    subprocess.check_call(["adb", "shell", "monkey", "-p", PACKAGE, "-c", "android.intent.category.LAUNCHER", "1"])

    def pid():
        state = subprocess.run(["adb", "shell", "pidof", PACKAGE], capture_output=True, text=True)
        return state.stdout.strip() if state.returncode == 0 else ""

    def ended():
        return pid() == ""

    def stacks():
        # Every thread's native and Java stack, as a tombstone would have
        subprocess.run(["adb", "shell", "debuggerd", "-b", pid()])

    # The emulator's GPS reports a fix when the console gives it one, so it is given LOCATION every two seconds
    # while the tests run. The console takes the longitude first
    done = threading.Event()

    def locate():
        latitude, longitude, altitude = LOCATION
        reported = False
        while not done.is_set():
            fixed = subprocess.run(["adb", "emu", "geo", "fix", str(longitude), str(latitude), str(altitude)], capture_output=True, text=True)
            if fixed.returncode != 0 and not reported:
                print("The emulator's location could not be given: " + (fixed.stdout + fixed.stderr).strip(), flush=True)
                reported = True
            done.wait(2)

    threading.Thread(target=locate, daemon=True).start()

    try:
        # The process takes a moment to start, and pidof finds nothing before it has
        time.sleep(5)
        line = follow(["adb", "logcat", "-v", "brief"], args.timeout, args.stall, ended, stacks)
    finally:
        done.set()

    if line is None:
        symbolize_android_crash(args.ndk)

    return line


def symbolize_android_crash(ndk):
    """Prints the native crash a run ended in, symbolized against the library the build left unstripped in its obj
    folder, and keeps both in bin/android/crash for the job's artifact. The APK carries the library stripped, so a
    tombstone in the log names only offsets in it, and the function that faulted could not be named (#2758)."""
    log = subprocess.run(["adb", "logcat", "-d", "-v", "brief"], capture_output=True, text=True, errors="replace").stdout
    if "Fatal signal" not in log and "*** *** *** *** *** ***" not in log:
        return

    found = glob.glob(os.path.join(HERE, "bin/android/obj/libApplicationMain*.so"))
    if not found:
        print("The run ended in a native crash, and the build left no libApplicationMain in bin/android/obj", flush=True)
        return

    library = max(found, key=os.path.getmtime)
    kept = os.path.join(HERE, "bin/android/crash")
    os.makedirs(kept, exist_ok=True)
    # ndk-stack finds a frame's library by the name the device gave it
    shutil.copyfile(library, os.path.join(kept, "libApplicationMain.so"))
    logcat = os.path.join(kept, "logcat.txt")
    with open(logcat, "w", encoding="utf-8") as file:
        file.write(log)

    tool = None
    for root in [ndk, os.environ.get("ANDROID_NDK_ROOT"), os.environ.get("ANDROID_NDK_HOME")]:
        if root and os.path.isfile(os.path.join(root, "ndk-stack")):
            tool = os.path.join(root, "ndk-stack")
            break
    if tool is None:
        tool = shutil.which("ndk-stack")
    if tool is None:
        print("The run ended in a native crash, and ndk-stack wasn't found to symbolize it: give the NDK with --ndk", flush=True)
        return

    print("The native crash, symbolized by ndk-stack against " + os.path.relpath(library, HERE) + ":", flush=True)
    subprocess.run([tool, "-sym", kept, "-i", logcat])


def run_ios(args):
    app = newest("bin/ios/**/*-iphonesimulator/*.app")
    device = args.device

    if device is None:
        listing = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"]))
        iphones = [d for runtime, devices in listing["devices"].items() if "iOS" in runtime for d in devices if d["name"].startswith("iPhone")]
        if not iphones:
            sys.exit("No iPhone simulator is available")
        device = iphones[-1]["udid"]
        print("Using the " + iphones[-1]["name"] + " simulator, " + device, flush=True)

    # With the Mac's keyboard connected to it, the simulator shows no keyboard on the screen, and the tests
    # check that text input shows one
    subprocess.run(["defaults", "write", "com.apple.iphonesimulator", "ConnectHardwareKeyboard", "-bool", "false"])
    subprocess.run(["xcrun", "simctl", "boot", device])
    subprocess.check_call(["xcrun", "simctl", "bootstatus", device, "-b"])
    print("Installing " + app, flush=True)
    subprocess.check_call(["xcrun", "simctl", "install", device, app])
    # GeolocationTest reads the simulator's location, which the user would otherwise be asked for
    latitude, longitude, altitude = LOCATION
    subprocess.run(["xcrun", "simctl", "privacy", device, "grant", "location", PACKAGE])
    subprocess.run(["xcrun", "simctl", "location", device, "set", str(latitude) + "," + str(longitude)])
    # A location set once is given once, so a stop that left the updates running would go unseen. The simulator walks
    # to a point 5 m north and back, slowly enough to last the run, which gives a fix every second
    here = str(latitude) + "," + str(longitude)
    north = str(latitude + 0.00005) + "," + str(longitude)
    subprocess.run(["xcrun", "simctl", "location", device, "start", "--speed=0.01", "--interval=1", here, north, here, north, here, north])

    executable = os.path.splitext(os.path.basename(app))[0]

    def process():
        # A simulator's application is a process of the Mac's own, run from the copy simctl installed, which ends
        # with the bundle's name and the executable's
        return subprocess.run(["pgrep", "-n", "-f", "/" + executable + ".app/" + executable], capture_output=True, text=True).stdout.strip()

    def stacks():
        found = process()
        if found:
            subprocess.run(["sample", found, "3"])

    # --console-pty gives the application's output, and returns when it ends
    launched = time.time()
    line = follow(["xcrun", "simctl", "launch", "--console-pty", "--terminate-running-process", device, PACKAGE], args.timeout,
        args.stall, None, stacks)

    if line is None:
        # How the application ended, where it gave no report: whether it ended at all, what the system said of it in
        # the run's last minute, and the crash report a native crash leaves (#2745)
        found = process()
        print(("The application is still running, as process " + found) if found else "The application is no longer running",
            flush=True)
        print_system_log(device, executable)
        print_crash_report(launched)

    return line


def print_system_log(device, executable):
    """Prints what the simulator's log says of the application over the last minute: its own messages, and those of
    the system about it, as the reason it was ended."""
    predicate = 'process == "' + executable + '" OR eventMessage CONTAINS "' + PACKAGE + '"'
    shown = subprocess.run(["xcrun", "simctl", "spawn", device, "log", "show", "--last", "1m", "--style", "compact",
        "--predicate", predicate], capture_output=True, text=True, errors="replace")
    lines = (shown.stdout + shown.stderr).splitlines()
    print("The simulator's log of the application over the last minute, " + str(len(lines)) + " lines"
        + (", the last 400" if len(lines) > 400 else "") + ":", flush=True)
    for line in lines[-400:]:
        print("  " + line, flush=True)


def print_crash_report(since, folder=None):
    """Prints the newest crash report a simulator's TestMain left on the Mac since `since`, the crashing thread
    first. A native crash ends the run with no exception and no report of its own (#2745)."""
    folder = folder or os.path.expanduser("~/Library/Logs/DiagnosticReports")

    def reports():
        return [path for path in glob.glob(os.path.join(folder, "TestMain*")) if os.path.getmtime(path) >= since - 1]

    # The report is written after the crash, by ReportCrash, which may take most of a minute
    found = reports()
    waited = 0
    while not found and waited < 60:
        time.sleep(2)
        waited += 2
        found = reports()
    if not found:
        print("TestMain left no crash report in " + folder + " within " + str(waited) + " s", flush=True)
        return

    path = max(found, key=os.path.getmtime)
    print("Crash report " + path, flush=True)
    text = open(path, encoding="utf-8", errors="replace").read()

    try:
        # An .ips report is a line of JSON about it, then the report as JSON
        report = json.loads(text.split("\n", 1)[1])
        images = report.get("usedImages", [])
        exception = report.get("exception", {})
        print("Exception " + str(exception.get("type")) + ", " + str(exception.get("signal")) + ", " + str(exception.get("subtype", "")), flush=True)
        threads = report.get("threads", [])
        crashed = report.get("faultingThread", 0)

        for index in [crashed] + [i for i in range(len(threads)) if i != crashed]:
            thread = threads[index]
            frames = thread.get("frames", [])
            print("Thread " + str(index) + (", which crashed" if index == crashed else "") + ": " + str(thread.get("name", thread.get("queue", ""))), flush=True)
            for number, frame in enumerate(frames[:60] if index == crashed else frames[:12]):
                image = frame.get("imageIndex", -1)
                name = images[image].get("name", "?") if 0 <= image < len(images) else "?"
                symbol = frame.get("symbol", hex(frame.get("imageOffset", 0)))
                print("  %2d %s %s" % (number, name, symbol), flush=True)
    except Exception as error:
        print("The report isn't JSON (" + str(error) + "), so it follows as it is", flush=True)
        print(text[:20000], flush=True)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("platform", choices=["android", "ios"])
    parser.add_argument("--timeout", type=float, default=2400, help="seconds to wait for the results")
    parser.add_argument("--stall", type=float, default=300, help="seconds without a test starting after which the run is stuck")
    parser.add_argument("--device", help="the iOS simulator to run on, by UDID")
    parser.add_argument("--ndk", help="the Android NDK whose ndk-stack symbolizes a native crash")
    args = parser.parse_args()

    line = run_android(args) if args.platform == "android" else run_ios(args)

    if line is None:
        print("The tests gave no results", flush=True)
        return 1

    return 0 if "success: true" in line else 1


if __name__ == "__main__":
    sys.exit(main())
