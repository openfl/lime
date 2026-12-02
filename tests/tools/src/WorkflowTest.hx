import hxp.Path;
import sys.FileSystem;
import sys.io.File;
import utest.Assert;
import utest.Test;

/**
	What .github/workflows/main.yml must run, read from the workflow itself, so a suite or a platform
	that CI should cover can't be left out, or dropped later, without a failing test. Each test names
	the issue that found the gap.

	The workflow is read as its own layout gives it: a job is a key two spaces in under `jobs:`, and a
	step an item six spaces in under the job's `steps:`. Its comments are left out, as they run nothing,
	so a comment that names a suite doesn't pass for a step that runs it.

	Where an issue's "Expected" takes more than one way of closing the gap, the test takes each.
**/
class WorkflowTest extends Test
{
	private var jobs:Map<String, String>;
	private var workflow:String;

	public function new()
	{
		super();
	}

	public function setup():Void
	{
		workflow = read(Path.combine(LimeRepo.path(), ".github/workflows/main.yml"));
		jobs = readJobs(workflow);
	}

	// A step that runs a test suite without a timeout holds its runner for GitHub's default of six
	// hours when the suite hangs, as the tools tests could (#2705)
	public function testEveryStepThatRunsTestsHasATimeout():Void
	{
		var missing = [];

		for (job in jobs.keys())
		{
			var text = jobs.get(job);
			var jobTimeout = ~/^    timeout-minutes:/m.match(text);

			for (step in steps(text))
			{
				var runsTests = step.indexOf("haxe test") > -1 || step.indexOf("lime test ") > -1 || step.indexOf("lime run ") > -1;
				if (runsTests && !jobTimeout && step.indexOf("timeout-minutes:") == -1)
				{
					missing.push(job + ": " + stepName(step));
				}
			}
		}

		missing.sort(Reflect.compare);
		Fixture.assertSame([], missing);
	}

	// Each suite in tests/ runs in CI, or isn't kept, as the issue takes either: tests/frame-loop was
	// built by nothing, and tests/runtime is a leftover munit suite that can't run (#2641)
	public function testEverySuiteInTestsRunsInCI():Void
	{
		var unrun = [];
		var tests = Path.combine(LimeRepo.path(), "tests");

		for (name in FileSystem.readDirectory(tests))
		{
			if (!FileSystem.isDirectory(Path.combine(tests, name))) continue;
			if (workflow.indexOf("tests/" + name) == -1) unrun.push("tests/" + name);
		}

		unrun.sort(Reflect.compare);
		Fixture.assertSame([], unrun);
	}

	// The tools' Windows and macOS paths (path handling, Wine, icon resources, Xcode project output)
	// are only checked as far as Linux can, native-desktop and the video smoke test leave out the
	// platforms with backends of their own, and frame-loop, the Windows frame loop bench, is built by
	// nothing while it is kept (#2641)
	public function testEachSuiteRunsOnThePlatformsItCovers():Void
	{
		assertJobRuns("windows", "working-directory: tests/tools", "the tools tests");
		assertJobRuns("macos", "working-directory: tests/tools", "the tools tests");
		assertJobRuns("windows", "tests/video-smoke", "the video smoke test, for Media Foundation");
		assertJobRuns("linux", "tests/native-desktop", "the native-desktop tests");
		assertJobRuns("macos", "tests/native-desktop", "the native-desktop tests");

		if (FileSystem.exists(Path.combine(LimeRepo.path(), "tests/frame-loop")))
		{
			assertJobRuns("windows", "tests/frame-loop", "the frame loop bench");
		}
	}

	// tests/unit/soak.py counts the tests that fail now and then, and is only run by hand (#2641)
	public function testTheUnitTestsAreSoakedOnASchedule():Void
	{
		var scheduled = false;
		var workflows = Path.combine(LimeRepo.path(), ".github/workflows");

		for (name in FileSystem.readDirectory(workflows))
		{
			var text = read(Path.combine(workflows, name));
			if (text.indexOf("schedule:") > -1 && text.indexOf("soak.py") > -1) scheduled = true;
		}

		Assert.isTrue(scheduled, "no workflow runs tests/unit/soak.py on a schedule");
	}

	// The haxelib was packaged only once every test of every platform job had passed, and only the macos job, on an
	// arm64 label that had no runners for a day, built the Apple silicon natives, so no package could be made. The
	// package waits on the builds, not the tests: it runs unless the run was cancelled, and a missing native fails
	// its download. A job of their own builds the Apple silicon natives, and runs no tests
	public function testThePackageWaitsOnTheNativesAndNotTheTests():Void
	{
		var packaged = job("package-haxelib");
		var needs = ~/(^|\n)    needs: \[([^\]]*)\]/;
		var needed = needs.match(packaged) ? [for (name in needs.matched(2).split(",")) StringTools.trim(name)] : [];

		Assert.isTrue(~/\n    if: \$\{\{ !cancelled\(\)/.match(packaged), "package-haxelib runs only when every job it needs passed its tests");
		Assert.contains("macos-natives", needed, "package-haxelib doesn't need macos-natives: " + needed.join(", "));
		Assert.isFalse(needed.indexOf("macos") > -1, "package-haxelib waits on the macos job's tests: " + needed.join(", "));
		Assert.isFalse(packaged.indexOf("continue-on-error") > -1, "a download in package-haxelib goes on without its native");

		// A run of package-haxelib alone has none of the natives it packages, so the input says which jobs to name with it
		var jobsInput = ~/\n      jobs:\n        description: ([^\n]*)/;
		Assert.isTrue(jobsInput.match(workflow), "the jobs input has no description");
		if (jobsInput.match(workflow))
		{
			var said = jobsInput.matched(1);
			var list = ~/([a-z0-9-]+(,[a-z0-9-]+)+)\s*$/;
			var named = list.match(said) ? list.matched(1).split(",") : [];
			for (name in needed)
			{
				if (name != "gate") Assert.isTrue(named.indexOf(name) > -1, "the jobs input doesn't say that a package run needs " + name + ": " + said);
			}
			Assert.isTrue(named.indexOf("package-haxelib") > -1, "the jobs input doesn't show a package run's list: " + said);
		}

		var natives = job("macos-natives");
		Assert.isTrue(~/lime rebuild macos\b[^\n]*-arm64/.match(natives), "the macos-natives job doesn't build lime.ndll for arm64");
		Assert.isTrue(natives.indexOf("name: MacArm64-NDLL") > -1 && natives.indexOf("name: MacArm64-Hashlink") > -1,
			"the macos-natives job doesn't upload MacArm64-NDLL and MacArm64-Hashlink");
		Assert.isFalse(~/lime test\b/.match(natives), "the macos-natives job runs tests, which the package would wait on");
		Assert.isTrue(job("macos").indexOf("name: MacArm64-NDLL") > -1 && job("macos").indexOf("upload-artifact") == -1,
			"the macos job doesn't take its natives from macos-natives, or uploads its own");

		// A job that needs the package runs once the package is made, whatever the tests before it did: GitHub's default
		// condition counts a failed test job the package needs, so the samples were skipped with a package made
		var built = 0;
		for (name in jobs.keys())
		{
			var text = jobs.get(name);
			if (!~/\n    needs: \[?package-haxelib\]?\n/.match("\n" + text)) continue;
			built++;
			Assert.isTrue(~/\n    if: \$\{\{ !cancelled\(\) && needs\.package-haxelib\.result == 'success' \}\}/.match("\n" + text),
				"the " + name + " job is skipped when a test job before the package fails, though the package is made");
		}
		Assert.isTrue(built >= 4, "only " + built + " jobs are built with the package");
	}

	// The changelog adds -arm64 for HashLink/C on Apple silicon, with binaries from
	// `lime rebuild hl -arm64`, but CI never builds, packages or uses them (#2616). The haxelib carries
	// them, or the changelog says plainly that it doesn't and they must be rebuilt, as the issue takes
	// either; the macos-natives job builds them in both, and the macos job uses them
	public function testHashLinkForAppleSiliconIsBuiltPackagedAndUsed():Void
	{
		Assert.isTrue(~/lime rebuild hl\b[^\n]*-arm64/.match(job("macos-natives")), "the macos-natives job doesn't run lime rebuild hl -arm64");

		var packaged = job("package-haxelib");
		var notShipped = ~/(not|n't) (be )?(included|shipped|packaged|in the haxelib)/;
		var said = [for (line in Fixture.changelogLines()) if (line.indexOf("-arm64") > -1 && line.indexOf("HashLink") > -1 && notShipped.match(line)) line];
		Assert.isTrue(packaged.indexOf("hl/MacArm64") > -1 || packaged.indexOf("MacArm64-Hashlink") > -1 || said.length > 0,
			"the haxelib isn't packaged with templates/bin/hl/MacArm64, and the changelog doesn't say it isn't");

		Assert.isTrue(~/lime build\b[^\n]*\bhlc\b[^\n]*-arm64/.match(workflow), "no sample is built with lime build hlc -arm64");
	}

	// A native crash on the Android emulator left a tombstone of raw offsets in the stripped library the APK carries,
	// and no artifact had the unstripped one, so the function that faulted could not be named (#2758). The run
	// symbolizes a crash with the NDK's ndk-stack against the build's unstripped library, and the job keeps both
	public function testAnAndroidEmulatorCrashIsSymbolizedAndKept():Void
	{
		var android = job("android");
		var script = read(Path.combine(LimeRepo.path(), "tests/unit/mobile_run.py"));

		Assert.isTrue(~/mobile_run\.py android[^\n]*--ndk /.match(android), "the emulator run isn't given the NDK to symbolize a crash with");
		Assert.isTrue(script.indexOf("\"-sym\"") > -1 && script.indexOf("bin/android/obj/libApplicationMain") > -1,
			"mobile_run.py doesn't run ndk-stack against the unstripped library in bin/android/obj");
		Assert.isTrue(~/upload-artifact[\s\S]*?path: tests\/unit\/bin\/android\/crash\//.match(android),
			"the android job doesn't keep the library and the log of a run that crashed");
	}

	// A step whose only condition is `!inputs.tests` runs only while every step before it has passed, so a check that
	// failed in the macos job skipped software OpenGL, video, MoltenVK, the HashLink/C sample, the samples and ANGLE
	// on Apple silicon. Each step of that job runs unless the run was cancelled
	public function testTheMacOSJobsStepsRunAfterAStepFails():Void
	{
		var macos = job("macos");
		var steps = macos.split("\n      - ");
		for (step in steps)
		{
			var condition = ~/\n        if: \$\{\{ ([^\n]*) \}\}/;
			if (condition.match(step))
			{
				Assert.isTrue(condition.matched(1).indexOf("!cancelled()") > -1 || condition.matched(1).indexOf("always()") > -1,
					"a step of the macos job is skipped once a step before it fails: " + step.split("\n")[0]);
			}
		}
	}

	// The unit tests past 24.8 days run the whole suite with the clock past 2^31 ms, which grew past the step's ten
	// minutes once the leak tests measured in rounds, and the video smoke test and the samples after it then went
	// unrun, as they ran only while every step before them passed. The step has the time of the suite, and each step of
	// the linux job runs unless the run was cancelled
	public function testTheLinuxStepPast24Point8DaysHasTimeForTheSuiteAndTheStepsAfterItRun():Void
	{
		var linux = job("linux");
		var past = ~/name: Run unit tests past 24\.8 days\n        if: [^\n]*\n(        #[^\n]*\n)*        timeout-minutes: ([0-9]+)/;
		Assert.isTrue(past.match(linux), "the linux job has no time limit for its unit tests past 24.8 days");
		if (past.match(linux)) Assert.isTrue(Std.parseInt(past.matched(2)) >= 20, "the unit tests past 24.8 days have " + past.matched(2) + " minutes for the whole suite");

		// With OpenAL's null driver of their own and no microphone, while the job says there is one, the capture tests
		// failed there, as they don't in the unit tests on C++
		var steps = linux.split("\n      - ");
		var pastStep = [for (step in steps) if (StringTools.startsWith(step, "name: Run unit tests past 24.8 days")) step];
		var cppStep = [for (step in steps) if (StringTools.startsWith(step, "name: Run unit tests on C++")) step];
		// The workflow is read with each alias expanded, so the settings are compared line by line
		var env = ~/\n        env:\n((          [^\n]*\n)+)/;
		Assert.isTrue(pastStep.length == 1 && cppStep.length == 1 && env.match(cppStep[0]), "the linux job has no unit tests on C++ or past 24.8 days");
		if (pastStep.length == 1 && cppStep.length == 1 && env.match(cppStep[0]))
		{
			var cppEnv = env.matched(1);
			Assert.isTrue(env.match(pastStep[0]) && env.matched(1) == cppEnv,
				"the unit tests past 24.8 days don't take the settings of the unit tests on C++:\n" + cppEnv);
		}

		for (step in steps)
		{
			var condition = ~/\n        if: \$\{\{ ([^\n]*) \}\}/;
			if (condition.match(step))
			{
				Assert.isTrue(condition.matched(1).indexOf("!cancelled()") > -1 || condition.matched(1).indexOf("always()") > -1,
					"a step of the linux job is skipped once a step before it fails: " + step.split("\n")[0]);
			}
		}
	}

	// The HashLink runtime for Apple silicon carries the Homebrew libraries it loads, whose names the tools change,
	// which left their signatures invalid, and Apple silicon loads no arm64 code with an invalid signature; nothing
	// ran that runtime to see it. Those libraries also set the oldest macOS it loads on, and `brew install` on the
	// macos-26 runner took bottles that need macOS 26, where 8.4's earlier runtime loaded on macOS 15. The
	// macos-natives job builds it on an Intel Mac unless a manual run asks for an arm64 runner, takes the same arm64
	// bottles on both, for the oldest macOS Homebrew builds for and checked against the sha256 Homebrew gives, and
	// checks each file it carries for its signature and for the oldest macOS the changelog gives
	public function testTheHashLinkRuntimeForAppleSiliconIsCheckedAndCanBeCrossBuilt():Void
	{
		var natives = job("macos-natives");
		var inputs = workflow.substr(0, workflow.indexOf("\njobs:\n"));

		Assert.isTrue(natives.indexOf("codesign --verify") > -1, "the macos-natives job doesn't check the HashLink runtime's signatures");
		Assert.isTrue(~/\n      apple-silicon:[\s\S]*?\n        default: intel-cross-build\n/.match(inputs),
			"the Intel cross-build isn't what the Apple silicon natives are built with unless a run asks otherwise");
		Assert.isTrue(~/runs-on: \$\{\{ inputs\.apple-silicon == 'arm64-runner' && 'macos-[0-9]+' \|\| 'macos-[0-9]+-intel' \}\}/.match(natives),
			"the macos-natives job doesn't run on an Intel Mac unless an arm64 runner is asked for");
		Assert.isTrue(natives.indexOf("formulae.brew.sh/api/formula/") > -1 && natives.indexOf("shasum -a 256 -c") > -1,
			"the macos-natives job doesn't check the bottles it takes against Homebrew's sha256");
		Assert.isFalse(~/brew install/.match(natives), "the macos-natives job installs the runner's own bottles, which need the runner's macOS");

		var floor = ~/OLDEST_MACOS: "([0-9]+)\.0"/;
		Assert.isTrue(floor.match(natives), "the macos-natives job doesn't check the oldest macOS the runtime loads on");
		if (floor.match(natives))
		{
			var said = [for (line in Fixture.changelogLines()) if (line.indexOf("-arm64") > -1 && line.indexOf("macOS " + floor.matched(1) + " or later") > -1) line];
			Assert.isTrue(said.length > 0, "the changelog doesn't say that HashLink on Apple silicon needs macOS " + floor.matched(1) + " or later");
		}
	}

	// On Android and iOS CI only builds, so what 8.4 changes at run time there is never run, and tvOS
	// isn't built at all (#2644)
	public function testMobileTargetsRunTheUnitTestsAndTVOSIsBuilt():Void
	{
		var android = job("android");
		Assert.isTrue(android.indexOf("emulator") > -1 && android.indexOf("tests/unit") > -1, "the android job runs no unit tests on an emulator");

		var ios = job("ios");
		Assert.isTrue((ios.indexOf("simctl") > -1 || ~/lime test ios[^\n]*-simulator/.match(ios)) && ios.indexOf("tests/unit") > -1, "the ios job runs no unit tests on a simulator");

		Assert.isTrue(~/lime (build|rebuild) [^\n]*\btvos\b/.match(workflow), "nothing builds for tvOS");
	}

	// Tests gated on an environment variable pass with a trace where it isn't set, and CI never sets
	// most of them, so microphone and camera capture, new in 8.4, never run, and the system trust
	// settings test runs on one macOS job of two (#2638). A test that can't run anywhere in CI may
	// instead be listed in tests/unit as run by hand, as the issue takes, in a file of its own there.
	// The two displays of different scales it asks for aren't read from the workflow here. SecureStorage on
	// Linux needs a keyring, which a runner doesn't have until a job starts one
	public function testGatedTestsRunInSomeJob():Void
	{
		for (name in ["LIME_TEST_MICROPHONE", "LIME_TEST_CAMERA", "LIME_TEST_SECURE_STORAGE"])
		{
			Assert.isTrue(new EReg(name + '(: "?1"?|=1)', "").match(workflow) || listedAsRunByHand(name),
				"no job sets " + name + ", and tests/unit doesn't list its tests as run by hand");
		}

		for (name in ["macos", "macos-intel"])
		{
			Assert.isTrue(job(name).indexOf("LIME_TEST_TRUST_SETTINGS") > -1, "the " + name + " job doesn't install the trust settings and set LIME_TEST_TRUST_SETTINGS");
		}

		// Windows distrusts a CA by putting it in the Disallowed store, which the system trust test checks Lime
		// follows there too (#2600)
		var windows = job("windows");
		Assert.isTrue(windows.indexOf("LIME_TEST_TRUST_SETTINGS") > -1 && windows.indexOf("Disallowed") > -1,
			"the windows job doesn't put the test CA in the Disallowed store and set LIME_TEST_TRUST_SETTINGS");
	}

	// The unit tests ran on every target but HTML5, whose only job builds the samples, so the HTML5-only
	// tests and the HTML5 side of the shared ones were only ever run by hand (#2623). A job builds them for
	// HTML5, narrowed by the same tests input as the others, and runs them in a headless browser: in the same
	// step with lime test, or in a step after it, as a Playwright script does. lime test html5 alone serves the
	// page and waits for a browser it can't open there, and a job that only installs a browser, or prints its
	// version, runs nothing, so the browser has to be started on the tests from the build on
	public function testTheUnitTestsRunOnHTML5InAHeadlessBrowser():Void
	{
		var found = 0;

		for (name in jobs.keys())
		{
			var all = steps(jobs.get(name));
			var first = -1;

			for (i in 0...all.length)
			{
				if (buildsTheUnitTestsForHTML5(all[i]))
				{
					if (first == -1) first = i;
					Assert.isTrue(all[i].indexOf("UTEST_ARGS") > -1, "the step isn't narrowed by the tests input: " + name + ": " + stepName(all[i]));
				}
			}

			if (first == -1) continue;

			found++;
			var runs = [for (i in first...all.length) if (opensTheTestsInAHeadlessBrowser(all[i])) all[i]];
			Assert.isTrue(runs.length > 0, "the " + name + " job builds the unit tests for HTML5, but no step from there on opens them in a headless browser");
		}

		Assert.isTrue(found > 0, "no job builds the unit tests in tests/unit for HTML5");
	}

	// The Linux jobs run the tests under xvfb-run with no window manager and no tray, so windows can't be
	// minimised or maximised, the background frame rate, the fullscreen state after those changes and the tray
	// icon events were never tested there (#2634). Each Linux job that runs the unit tests starts a window manager
	// and a tray host, and says so with LIME_TEST_WINDOW_MANAGER, which turns a missing window event into a failure
	public function testTheLinuxJobsGiveTheTestsAWindowManagerAndATray():Void
	{
		for (name in ["linux", "linux-arm64"])
		{
			var text = job(name);
			Assert.isTrue(~/\b(openbox|fluxbox|xfwm4|metacity|marco|icewm|matchbox-window-manager|twm|i3)\b/.match(text), "the " + name + " job starts no window manager");
			Assert.isTrue(~/\b(stalonetray|trayer|snixembed|xfce4-panel|tint2)\b/.match(text), "the " + name + " job starts no tray host");
			Assert.isTrue(setForTheUnitTests(name, "LIME_TEST_WINDOW_MANAGER", "1"), "the " + name + " job doesn't set LIME_TEST_WINDOW_MANAGER for its unit tests");
		}
	}

	// No desktop runner had a shown OpenGL window whose swaps wait for the display, so the pacing tests said so and
	// passed everywhere, and vertical sync that held nothing, or an idle step that never ran while swaps paced the
	// frames, couldn't fail (#2634, #2647, #2636). The jobs whose swaps are known to wait say so with LIME_TEST_VSYNC,
	// which turns swaps that don't wait into a failure: the macOS runners, whose swaps reach about half the reported
	// rate. Under Xvfb with llvmpipe swaps never wait, and the Windows runners have no OpenGL context (#2630), so a job
	// joins the list once a fork run shows a waiting swap there
	public function testTheJobsWithASwapThatWaitsSayTheyHaveOne():Void
	{
		for (name in ["macos", "macos-intel"])
		{
			Assert.isTrue(setForTheUnitTests(name, "LIME_TEST_VSYNC", "1"), "the " + name + " job doesn't set LIME_TEST_VSYNC for its unit tests, whose swaps wait");
		}
	}

	// Every runner had one display, so a window asked for another display, or one that isn't connected, opened where
	// one that ignored the request does (#2637). Under xvfb-run, a Linux job gives the tests two displays: two Xvfb
	// screens with Xinerama, or one screen with two RandR monitors
	public function testALinuxJobGivesTheTestsTwoDisplays():Void
	{
		var found = [for (name in ["linux", "linux-arm64"]) if (~/-screen 1 |\+xinerama|xrandr\s+--setmonitor/.match(job(name))) name];
		Assert.isTrue(found.length > 0, "no Linux job gives the tests a second display");
	}

	// macOS slows an application nobody can see, so its background frame rate floors were too low to tell a rate of
	// 0 from the default cap (#2653), and no minimise event came within 10 seconds there (#2634). The macOS jobs turn
	// App Nap off, or the test process holds it off itself with NSProcessInfo's beginActivity, and the jobs say so
	// with LIME_TEST_APP_NAP, which gives macOS the usual floors
	public function testTheMacOSJobsTurnAppNapOff():Void
	{
		var heldOffByTheTests = ~/beginActivity|NSActivityUserInitiated/.match(textUnder(Path.combine(LimeRepo.path(), "tests/unit/src")));

		for (name in ["macos", "macos-intel"])
		{
			Assert.isTrue(heldOffByTheTests || job(name).indexOf("NSAppSleepDisabled") > -1, "the " + name + " job doesn't turn App Nap off");
			Assert.isTrue(setForTheUnitTests(name, "LIME_TEST_APP_NAP", "off"), "the " + name + " job doesn't set LIME_TEST_APP_NAP to off for its unit tests");
		}
	}

	// The refresh rate fallback of #2474 is for Linux, where the window's mode has no rate, but Xvfb's modes have
	// none either, so its tests skipped on the one platform they are for (#2672). A Linux job gives the display modes
	// with rates, as Xorg's dummy driver does, and says so with LIME_TEST_DISPLAY_REFRESH
	public function testALinuxJobGivesTheDisplayARefreshRate():Void
	{
		var found = [];

		for (name in ["linux", "linux-arm64"])
		{
			var text = job(name);
			if (~/xserver-xorg-video-dummy|Driver\s+\\?"dummy|xrandr\s+--newmode/.match(text) && setForTheUnitTests(name, "LIME_TEST_DISPLAY_REFRESH", "1"))
			{
				found.push(name);
			}
		}

		Assert.isTrue(found.length > 0, "no Linux job runs the tests on a display whose modes have refresh rates, with LIME_TEST_DISPLAY_REFRESH set");
	}

	// SDL's relative mouse mode is one for the process, and WindowStateTest's check that one window unlocks the mouse
	// another locked locks the real pointer, so it runs only where LIME_TEST_MOUSE_LOCK is 1 (#2578)
	public function testTheMouseLockTestRunsInSomeJob():Void
	{
		Assert.isTrue(~/LIME_TEST_MOUSE_LOCK(: "?1"?|=1)/.match(workflow), "no job sets LIME_TEST_MOUSE_LOCK, so the mouse lock shared between windows is never tested");
	}

	// The Windows runners have no OpenGL context, and the OpenGL tests pass with a trace without one unless
	// -Dlime_test_require_opengl is given, which only Linux gave, so on Windows they never ran on Neko or HashLink and
	// a lost context passed (#2630). The windows job runs both OpenGL suites under software GL on each target it runs
	// the unit tests on, requiring a context
	public function testWindowsRunsTheOpenGLTestsWithAContextOnEachTarget():Void
	{
		assertOpenGLRunsOnEachTarget("windows", ["OpenGLTest", "VideoTextureOpenGLTest"]);
	}

	// The macOS runners give a GL 2.1 context, where the WebGL2, sync, transform feedback and buffer mapping tests
	// skip, and the software GL step ran OpenGLTest on C++ alone without requiring a context (#2631). The macos job
	// runs the OpenGL tests under software GL on each target it runs the unit tests on, requiring a context. HashLink
	// joins those targets once it is built for Apple silicon (#2616)
	public function testMacOSRunsTheOpenGLTestsWithAContextOnEachTarget():Void
	{
		assertOpenGLRunsOnEachTarget("macos", ["OpenGLTest"]);
	}

	// Every software-gl step set LIME_SOFTWARE_GL=1, which forces the software renderer from the start, so the
	// fallback software-gl is for, the probe on Linux and the retry on Windows and macOS, never ran (#2707). Some step
	// runs the software-gl OpenGL tests without forcing it, and requires a context, so a fallback that gives none fails
	public function testTheSoftwareGLFallbackRunsUnforcedInSomeJob():Void
	{
		var unforced = [];
		var forcing = ~/LIME_SOFTWARE_GL(: "?1"?|=1)/;
		var stepsStart = ~/(^|\n)    steps:/;

		for (name in jobs.keys())
		{
			var text = jobs.get(name);
			var jobForces = stepsStart.match(text) && forcing.match(text.substring(0, stepsStart.matchedPos().pos));

			for (step in steps(text))
			{
				var command = joinContinuedLines(step);
				if (command.indexOf("-Dsoftware-gl") > -1 && runsSuite(command, "OpenGLTest") && command.indexOf("-Dlime_test_require_opengl") > -1
					&& !forcing.match(command) && !jobForces)
				{
					unforced.push(name + ": " + stepName(step));
				}
			}
		}

		Assert.isTrue(unforced.length > 0, "no step runs the software-gl OpenGL tests without LIME_SOFTWARE_GL set to 1, requiring a context, so the automatic fallback never runs");
	}

	// The VK classes pass Haxe arrays where the HashLink declarations take hl.NativeArray, so the API didn't compile on
	// HashLink, and no job ever built it there (#2683). The Vulkan smoke test ran on Linux lavapipe alone (#2706). Some
	// job runs it on HashLink, and one on Windows: runs it, as a build alone or an upload of what was built shows nothing
	public function testTheVulkanSmokeTestRunsOnHashLinkAndWindows():Void
	{
		var hashLink = [];
		var windows = [];

		for (name in jobs.keys())
		{
			for (step in steps(jobs.get(name)))
			{
				if (step.indexOf("tests/vulkan-smoke") == -1 || step.indexOf("uses:") > -1) continue;
				var command = joinContinuedLines(step);
				if (~/lime test hl\b/.match(command) || ~/(^|\n)\s*(run:\s*)?(xvfb-run -a\s+)?hl\s/.match(command)) hashLink.push(name);
				if (~/lime test windows\b/.match(command) || (name == "windows" && ~/LimeVulkanSmoke\.exe/.match(command))) windows.push(name);
			}
		}

		Assert.isTrue(hashLink.length > 0, "no job runs the Vulkan smoke test on HashLink");
		Assert.isTrue(windows.length > 0, "no job runs the Vulkan smoke test on Windows");
	}

	// macOS and iOS run Vulkan through MoltenVK, from the lime-moltenvk haxelib, so the smoke test runs on macOS and
	// is built for iOS after a step that installs it
	public function testTheVulkanSmokeTestRunsOnMacOSAndIsBuiltForIOSWithMoltenVK():Void
	{
		var mac = [];
		var ios = [];

		for (name in jobs.keys())
		{
			var installed = false;

			for (step in steps(jobs.get(name)))
			{
				if (~/install-haxelib-libraries/.match(step) && ~/(^|\n)\s*lime-moltenvk\s+\d/.match(step)) installed = true;
				if (!installed || step.indexOf("tests/vulkan-smoke") == -1 || step.indexOf("uses:") > -1) continue;
				var command = joinContinuedLines(step);
				if (~/lime test mac\b/.match(command)) mac.push(name);
				if (~/lime build ios\b/.match(command)) ios.push(name);
			}
		}

		Assert.isTrue(mac.length > 0, "no job runs the Vulkan smoke test on macOS after installing MoltenVK");
		Assert.isTrue(ios.length > 0, "no job builds the Vulkan smoke test for iOS after installing MoltenVK");
	}

	// Whether a text file of its own in tests/unit, such as a README, names `variable`, as a list of the
	// tests that are run by hand
	private static function listedAsRunByHand(variable:String):Bool
	{
		var unit = Path.combine(LimeRepo.path(), "tests/unit");

		for (name in FileSystem.readDirectory(unit))
		{
			if (!StringTools.endsWith(name, ".md") && !StringTools.endsWith(name, ".txt")) continue;
			if (File.getContent(Path.combine(unit, name)).indexOf(variable) > -1) return true;
		}

		return false;
	}

	// A workflow file without its comment lines, which run nothing, as `#` starts a comment in YAML and
	// in the shell commands of a `run:`
	private static function read(path:String):String
	{
		var lines = StringTools.replace(File.getContent(path), "\r\n", "\n").split("\n");
		return expand([for (line in lines) if (!StringTools.startsWith(StringTools.trim(line), "#")) line]).join("\n");
	}

	/**
		The workflow's lines as GitHub runs them, for what these tests look for in a step: a YAML alias has its anchor's
		lines, and a step that runs the unit tests through the unit-tests action, a target at a time, has the lime test
		command the action runs
	**/
	private static function expand(lines:Array<String>):Array<String>
	{
		var anchor = ~/^(\s*)([A-Za-z0-9_-]+): &([A-Za-z0-9_-]+)\s*$/;
		var alias = ~/^(\s*)([A-Za-z0-9_-]+): \*([A-Za-z0-9_-]+)\s*$/;
		var anchors = new Map<String, Array<String>>();

		for (i in 0...lines.length)
		{
			if (!anchor.match(lines[i])) continue;
			var indent = anchor.matched(1).length;
			var block = [];
			var j = i + 1;
			while (j < lines.length && StringTools.trim(lines[j]) != "" && indentOf(lines[j]) > indent) block.push(lines[j++]);
			anchors.set(anchor.matched(3), block);
		}

		var resolved = [];
		for (line in lines)
		{
			if (alias.match(line) && anchors.exists(alias.matched(3)))
			{
				resolved.push(alias.matched(1) + alias.matched(2) + ":");
				for (entry in anchors.get(alias.matched(3))) resolved.push(entry);
			}
			else if (anchor.match(line))
			{
				resolved.push(anchor.matched(1) + anchor.matched(2) + ":");
			}
			else
			{
				resolved.push(line);
			}
		}

		var expanded = [];
		var i = 0;
		while (i < resolved.length)
		{
			if (!StringTools.startsWith(resolved[i], "      - "))
			{
				expanded.push(resolved[i++]);
				continue;
			}

			var step = [resolved[i++]];
			while (i < resolved.length && !StringTools.startsWith(resolved[i], "      - ")
				&& (StringTools.trim(resolved[i]) == "" || indentOf(resolved[i]) > 6))
			{
				step.push(resolved[i++]);
			}

			var text = step.join("\n");
			var target = ~/\n\s+target: ([^\n]+)/;
			if (text.indexOf("uses: ./.github/actions/unit-tests") > -1 && target.match(text))
			{
				var command = "        run: lime test " + StringTools.trim(target.matched(1)) + " -release -verbose -nocolor";
				var args = ~/\n\s+args: ([^\n]+)/;
				if (args.match(text)) command += " " + StringTools.trim(args.matched(1));
				step.push(command);
			}

			for (line in step) expanded.push(line);
		}

		return expanded;
	}

	private static function indentOf(line:String):Int
	{
		var count = 0;
		while (count < line.length && line.charAt(count) == " ") count++;
		return count;
	}

	/**
		Fails unless the job `name` runs each of `suites` with -Dsoftware-gl and -Dlime_test_require_opengl on every
		target it runs the unit tests on with the tests input
	**/
	private function assertOpenGLRunsOnEachTarget(name:String, suites:Array<String>, ?pos:haxe.PosInfos):Void
	{
		var lines = joinContinuedLines(job(name)).split("\n");
		var command = ~/lime test ([a-z0-9]+)\b/;
		// Software GL is for the native targets: AIR, which the windows job also tests, draws with Stage3D
		var native = ["neko", "hl", "cpp", "windows", "mac", "linux"];
		var targets = [];

		for (line in lines)
		{
			if (line.indexOf("UTEST_ARGS") > -1 && command.match(line) && native.indexOf(command.matched(1)) > -1
				&& targets.indexOf(command.matched(1)) == -1) targets.push(command.matched(1));
		}

		Assert.isTrue(targets.length > 0, "the " + name + " job runs the unit tests on no target", pos);

		for (target in targets)
		{
			var onTarget = new EReg("lime test " + target + "\\b", "");

			for (suite in suites)
			{
				var found = false;
				for (line in lines)
				{
					if (onTarget.match(line) && runsSuite(line, suite) && line.indexOf("-Dsoftware-gl") > -1 && line.indexOf("-Dlime_test_require_opengl") > -1) found = true;
				}

				Assert.isTrue(found, "the " + name + " job doesn't run " + suite + " on " + target + " with -Dsoftware-gl and -Dlime_test_require_opengl", pos);
			}
		}
	}

	/** Whether `text` narrows a run to `suite` by its whole name, so that OpenGLTest isn't VideoTextureOpenGLTest **/
	private static function runsSuite(text:String, suite:String):Bool
	{
		return new EReg("(UTEST_PATTERN=\"?|\\||\\()" + suite + "\\b", "").match(text);
	}

	/** `text` with each command continued over lines with a backslash put on one line **/
	private static function joinContinuedLines(text:String):String
	{
		return ~/\\\r?\n\s*/g.replace(text, " ");
	}

	private function assertJobRuns(name:String, text:String, what:String, ?pos:haxe.PosInfos):Void
	{
		Assert.isTrue(job(name).indexOf(text) > -1, "the " + name + " job doesn't run " + what, pos);
	}

	private function job(name:String):String
	{
		Assert.isTrue(jobs.exists(name), "the workflow has no " + name + " job");
		return jobs.exists(name) ? jobs.get(name) : "";
	}

	private static function readJobs(workflow:String):Map<String, String>
	{
		var jobs = new Map<String, String>();
		var start = workflow.indexOf("\njobs:\n");
		if (start == -1) return jobs;

		var name:String = null;
		var text = new StringBuf();
		var key = ~/^  ([A-Za-z0-9_-]+):\s*$/;

		for (line in workflow.substr(start + 7).split("\n"))
		{
			if (key.match(line))
			{
				if (name != null) jobs.set(name, text.toString());
				name = key.matched(1);
				text = new StringBuf();
			}
			else if (name != null)
			{
				text.add(line + "\n");
			}
		}

		if (name != null) jobs.set(name, text.toString());
		return jobs;
	}

	private static function steps(job:String):Array<String>
	{
		var found = [];
		var current:StringBuf = null;

		for (line in job.split("\n"))
		{
			// A comment says what the step after it does, and runs nothing
			if (StringTools.startsWith(StringTools.trim(line), "#")) continue;

			if (StringTools.startsWith(line, "      - "))
			{
				if (current != null) found.push(current.toString());
				current = new StringBuf();
			}

			if (current != null) current.add(line + "\n");
		}

		if (current != null) found.push(current.toString());
		return found;
	}

	// Run in tests/unit, as the workflow's other unit test steps are, or given the project before the target
	private static function buildsTheUnitTestsForHTML5(step:String):Bool
	{
		return ~/lime (build|test) (\S+ )?html5\b/.match(step) && step.indexOf("tests/unit") > -1;
	}

	// A browser started headless on the page lime test html5 serves or on the built output, a Playwright or
	// Puppeteer run on either, the Playwright runner, whose config names the page, or lime test html5 given a
	// headless browser on its own line. A command split over lines with a backslash is read as one line
	private static function opensTheTestsInAHeadlessBrowser(step:String):Bool
	{
		for (line in ~/\\\r?\n/g.replace(step, " ").split("\n"))
		{
			var page = ~/localhost|127\.0\.0\.1|bin\/html5/.match(line);

			if (~/--headless/.match(line) && page) return true;
			if (~/playwright|puppeteer/i.match(line) && (page || ~/playwright test\b/.match(line))) return true;
			if (~/lime test html5\b/.match(line) && ~/headless/i.match(line)) return true;
		}

		return false;
	}

	/**
		Whether the job `name` sets `variable` to `value` for its main unit test run: in the job's own env, or in a
		step that runs lime test with the tests input. A narrowed step of its own that sets it doesn't count.
	**/
	private function setForTheUnitTests(name:String, variable:String, value:String):Bool
	{
		var text = job(name);
		var set = new EReg(variable + "(: \"?" + value + "\"?|=" + value + ")", "");

		var stepsStart = ~/(^|\n)    steps:/;
		if (stepsStart.match(text) && set.match(text.substring(0, stepsStart.matchedPos().pos))) return true;

		for (step in steps(text))
		{
			if (~/lime test /.match(step) && step.indexOf("UTEST_ARGS") > -1 && set.match(step)) return true;
		}

		return false;
	}

	/** The text of every file under `path` **/
	private static function textUnder(path:String):String
	{
		var text = new StringBuf();
		for (name in FileSystem.readDirectory(path))
		{
			var child = Path.combine(path, name);
			if (FileSystem.isDirectory(child)) text.add(textUnder(child));
			else text.add(File.getContent(child));
		}
		return text.toString();
	}

	private static function stepName(step:String):String
	{
		var name = ~/name: ([^\n]+)/;
		return name.match(step) ? StringTools.trim(name.matched(1)) : StringTools.trim(step.split("\n")[0]);
	}
}
