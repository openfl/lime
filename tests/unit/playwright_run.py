"""Run the HTML5 unit tests in headless Chromium and exit with their result.

The tests are built with -Dtravis, so utest writes its plain report to the browser's console, and
TestMain names each test there as it starts. This opens the page lime run html5 serves, prints the
console as it comes, and waits for utest's results line.

    lime build html5 -release -Dtravis -Dlime-threads
    lime run html5 -nolaunch &
    python playwright_run.py http://localhost:3000

Needs Playwright for Python and its Chromium: pip install playwright, then
python -m playwright install --with-deps chromium.
"""

import argparse
import sys
import time

from playwright.sync_api import sync_playwright


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("url")
    parser.add_argument("--timeout", type=float, default=1500, help="seconds to wait for the results")
    parser.add_argument("--server-timeout", type=float, default=120, help="seconds to wait for the page to be served")
    args = parser.parse_args()

    result = {"line": None}
    began = time.time()

    def on_console(message):
        text = message.text
        print(text, flush=True)
        for line in text.splitlines():
            if line.startswith("results:"):
                result["line"] = line

    with sync_playwright() as playwright:
        # A browser refuses to play a video with sound until the user has used the page, and nobody does here, as
        # the desktop jobs give the tests an audio device to play to
        browser = playwright.chromium.launch(headless=True, args=["--autoplay-policy=no-user-gesture-required"])
        # GeolocationTest reads the browser's own location, which a page is given only once it is allowed, and expects
        # mobile_run.py's LOCATION
        context = browser.new_context(permissions=["geolocation"], geolocation={"latitude": 51.5007, "longitude": -0.1246, "accuracy": 5})
        page = context.new_page()
        page.on("console", on_console)
        page.on("pageerror", lambda error: print("Page error: " + str(error), flush=True))

        # lime run html5 starts its server in the background, so the first requests may find none
        while True:
            try:
                page.goto(args.url)
                break
            except Exception as error:
                if time.time() - began > args.server_timeout:
                    print("The page could not be opened: " + str(error), flush=True)
                    return 1
                time.sleep(1)

        while result["line"] is None and time.time() - began < args.timeout:
            page.wait_for_timeout(1000)

        browser.close()

    if result["line"] is None:
        print("The tests gave no results in %.0f seconds" % args.timeout, flush=True)
        return 1

    return 0 if "success: true" in result["line"] else 1


if __name__ == "__main__":
    sys.exit(main())
