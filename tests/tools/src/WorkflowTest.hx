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
	step an item six spaces in under the job's `steps:`.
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
		workflow = StringTools.replace(File.getContent(Path.combine(LimeRepo.path(), ".github/workflows/main.yml")), "\r\n", "\n");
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
				var runsTests = step.indexOf("haxe test") > -1 || step.indexOf("lime test ") > -1;
				if (runsTests && !jobTimeout && step.indexOf("timeout-minutes:") == -1)
				{
					missing.push(job + ": " + stepName(step));
				}
			}
		}

		missing.sort(Reflect.compare);
		Fixture.assertSame([], missing);
	}

	// Each suite in tests/ runs in CI, or isn't kept: tests/frame-loop was built by nothing, and
	// tests/runtime is a leftover munit suite that can't run (#2641)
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
	// are only checked as far as Linux can, and native-desktop and the video smoke test leave out the
	// platforms with backends of their own (#2641)
	public function testEachSuiteRunsOnThePlatformsItCovers():Void
	{
		assertJobRuns("windows", "working-directory: tests/tools", "the tools tests");
		assertJobRuns("macos", "working-directory: tests/tools", "the tools tests");
		assertJobRuns("windows", "tests/video-smoke", "the video smoke test, for Media Foundation");
		assertJobRuns("linux", "tests/native-desktop", "the native-desktop tests");
		assertJobRuns("macos", "tests/native-desktop", "the native-desktop tests");
	}

	// tests/unit/soak.py counts the tests that fail now and then, and is only run by hand (#2641)
	public function testTheUnitTestsAreSoakedOnASchedule():Void
	{
		var scheduled = false;
		var workflows = Path.combine(LimeRepo.path(), ".github/workflows");

		for (name in FileSystem.readDirectory(workflows))
		{
			var text = File.getContent(Path.combine(workflows, name));
			if (text.indexOf("schedule:") > -1 && text.indexOf("soak.py") > -1) scheduled = true;
		}

		Assert.isTrue(scheduled, "no workflow runs tests/unit/soak.py on a schedule");
	}

	// The changelog adds -arm64 for HashLink/C on Apple silicon, with binaries from
	// `lime rebuild hl -arm64`, but CI never builds, packages or uses them (#2616)
	public function testHashLinkForAppleSiliconIsBuiltPackagedAndUsed():Void
	{
		Assert.isTrue(~/lime rebuild hl [^\n]*-arm64/.match(job("macos")), "the macos job doesn't run lime rebuild hl -arm64");
		var packaged = job("package-haxelib");
		Assert.isTrue(packaged.indexOf("hl/MacArm64") > -1 || packaged.indexOf("MacArm64-Hashlink") > -1, "the haxelib isn't packaged with templates/bin/hl/MacArm64");
		Assert.isTrue(~/lime build [^\n]* hlc [^\n]*-arm64/.match(workflow), "no sample is built with lime build hlc -arm64");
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
	// settings test runs on one macOS job of two (#2638)
	public function testGatedTestsRunInSomeJob():Void
	{
		for (name in ["LIME_TEST_MICROPHONE", "LIME_TEST_CAMERA"])
		{
			Assert.isTrue(new EReg(name + '(: "?1"?|=1)', "").match(workflow), "no job sets " + name);
		}

		for (name in ["macos", "macos-intel"])
		{
			Assert.isTrue(job(name).indexOf("LIME_TEST_TRUST_SETTINGS") > -1, "the " + name + " job doesn't install the trust settings and set LIME_TEST_TRUST_SETTINGS");
		}
	}

	// The unit tests ran on every target but HTML5, whose only job builds the samples, so the HTML5-only
	// tests and the HTML5 side of the shared ones were only ever run by hand (#2623). A job builds them for
	// HTML5, narrowed by the same tests input as the others, and runs them in a headless browser: in the same
	// step with lime test, or in a step after it, as a Playwright script does
	public function testTheUnitTestsRunOnHTML5InAHeadlessBrowser():Void
	{
		var found = 0;

		for (name in jobs.keys())
		{
			var text = jobs.get(name);
			var builds = [for (step in steps(text)) if (~/lime (build|test) html5\b/.match(step) && step.indexOf("tests/unit") > -1) step];
			if (builds.length == 0) continue;

			found++;
			Assert.isTrue(~/headless|playwright|puppeteer|chromium|chrome/i.match(text), "the " + name + " job runs no headless browser");

			for (step in builds)
			{
				Assert.isTrue(step.indexOf("UTEST_ARGS") > -1, "the step isn't narrowed by the tests input: " + name + ": " + stepName(step));
			}
		}

		Assert.isTrue(found > 0, "no job builds the unit tests in tests/unit for HTML5");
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

	private static function stepName(step:String):String
	{
		var name = ~/name: ([^\n]+)/;
		return name.match(step) ? StringTools.trim(name.matched(1)) : StringTools.trim(step.split("\n")[0]);
	}
}
