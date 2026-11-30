"""Run the unit tests on an Android emulator or an iOS simulator and exit with their result.

lime test on these targets installs and launches the application, then follows its log for good, so
a run never ends. This installs the build lime build made, launches it, prints its output as it
comes, and waits for utest's results line.

    lime build android -emulator -debug
    python mobile_run.py android

    lime build ios -simulator -release
    python mobile_run.py ios

The Android emulator must be running, with adb on the path. For iOS, the first available iPhone
simulator is booted, unless --device names one.
"""

import argparse
import glob
import json
import os
import subprocess
import sys
import threading
import time

HERE = os.path.dirname(os.path.abspath(__file__))
PACKAGE = "org.openfl.lime.tests"


def newest(pattern):
    found = glob.glob(os.path.join(HERE, pattern), recursive=True)
    if not found:
        sys.exit("Nothing matches " + pattern + ": build the tests first")
    return max(found, key=os.path.getmtime)


def follow(command, timeout, ended=None):
    """Prints what command writes, line by line, and returns utest's results line, or None"""
    process = subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace")
    result = {"line": None}

    def read():
        for line in process.stdout:
            sys.stdout.write(line)
            sys.stdout.flush()
            index = line.find("results:")
            if index > -1:
                result["line"] = line[index:].strip()
                return

    reader = threading.Thread(target=read, daemon=True)
    reader.start()
    began = time.time()

    while reader.is_alive() and time.time() - began < timeout:
        if ended is not None and ended():
            # Whatever the application wrote before it ended is still to come
            reader.join(10)
            break
        reader.join(1)

    if process.poll() is None:
        process.kill()

    return result["line"]


def run_android(args):
    apk = newest("bin/android/**/outputs/apk/**/*.apk")
    print("Installing " + apk, flush=True)
    subprocess.check_call(["adb", "install", "-r", "-g", apk])
    subprocess.check_call(["adb", "logcat", "-c"])
    subprocess.check_call(["adb", "shell", "monkey", "-p", PACKAGE, "-c", "android.intent.category.LAUNCHER", "1"])

    def ended():
        state = subprocess.run(["adb", "shell", "pidof", PACKAGE], capture_output=True, text=True)
        return state.returncode != 0 or state.stdout.strip() == ""

    # The process takes a moment to start, and pidof finds nothing before it has
    time.sleep(5)
    return follow(["adb", "logcat", "-v", "brief"], args.timeout, ended)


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

    subprocess.run(["xcrun", "simctl", "boot", device])
    subprocess.check_call(["xcrun", "simctl", "bootstatus", device, "-b"])
    print("Installing " + app, flush=True)
    subprocess.check_call(["xcrun", "simctl", "install", device, app])
    # --console-pty gives the application's output, and returns when it ends
    return follow(["xcrun", "simctl", "launch", "--console-pty", "--terminate-running-process", device, PACKAGE], args.timeout)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("platform", choices=["android", "ios"])
    parser.add_argument("--timeout", type=float, default=2400, help="seconds to wait for the results")
    parser.add_argument("--device", help="the iOS simulator to run on, by UDID")
    args = parser.parse_args()

    line = run_android(args) if args.platform == "android" else run_ios(args)

    if line is None:
        print("The tests gave no results", flush=True)
        return 1

    return 0 if "success: true" in line else 1


if __name__ == "__main__":
    sys.exit(main())
