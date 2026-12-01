package app;

import lime.app.Application;
import lime.app.BusyWaitMode;
import lime.app.FrameOptions;
import lime.app.FrameProfile;
import lime.app.TimePrecision;
import utest.Assert;
import utest.Async;
import utest.Test;

/**
	`Application.frameOptions` and `frameProfile`, as code sets them: a few fields at a time, the profile apart from
	the options, and the options read back to change one. Nothing set `timePrecision` or `busyWait`, or checked that
	a field left out keeps what it was. Each test puts back the options and profile it found.
**/
@:access(lime.app.Application)
class FrameOptionsTest extends Test
{
	private var options:FrameOptions;
	private var profile:FrameProfile;
	private var configured:Bool;

	public function new()
	{
		super();
	}

	public function setup():Void
	{
		var application = Application.current;
		if (application == null) return;
		options = application.frameOptions;
		profile = application.frameProfile;
		configured = application.__frameConfigured;
	}

	public function teardown():Void
	{
		var application = Application.current;
		if (application == null) return;
		application.frameProfile = profile;
		application.frameOptions = options;
		// Setting them marks the frame timing as the application's, which windows made later then keep to
		application.__frameConfigured = configured;
	}

	// Options set a few at a time keep the others as they were, and read back as they were set
	public function testOptionsSetAFewAtATimeKeepTheRest():Void
	{
		var application = Application.current;
		if (application == null)
		{
			Assert.pass();
			return;
		}

		application.frameOptions = {idleFrameRate: 7, backgroundFrameRate: 12};
		application.frameOptions = {timePrecision: TimePrecision.MILLISECOND, busyWait: BusyWaitMode.ON};

		var read = application.frameOptions;
		Assert.equals(7, read.idleFrameRate, "the idle frame rate set before was lost when other options were set");
		Assert.equals(12, read.backgroundFrameRate, "the background frame rate set before was lost when other options were set");
		Assert.equals(TimePrecision.MILLISECOND, read.timePrecision);
		Assert.equals(BusyWaitMode.ON, read.busyWait);
		Assert.equals(options.uncapMode, read.uncapMode, "the uncap mode changed though it was not set");
	}

	// The profile and the options are set apart: a new profile keeps the options, as the documentation says the
	// options are combined with it
	public function testANewProfileKeepsTheOptions():Void
	{
		var application = Application.current;
		if (application == null)
		{
			Assert.pass();
			return;
		}

		application.frameOptions = {idleFrameRate: 9, timePrecision: TimePrecision.HIGH_RESOLUTION};
		application.frameProfile = FrameProfile.LOW_ENERGY;

		var read = application.frameOptions;
		Assert.equals(FrameProfile.LOW_ENERGY, application.frameProfile);
		Assert.equals(9, read.idleFrameRate, "a new profile took away the idle frame rate");
		Assert.equals(TimePrecision.HIGH_RESOLUTION, read.timePrecision, "a new profile took away the time precision");
	}

	// What frameOptions gives is a copy: changing it changes nothing until it is set again, so code can't change the
	// application's timing by accident, and setting it again applies the change
	public function testTheOptionsReadAreACopyUntilSet():Void
	{
		var application = Application.current;
		if (application == null)
		{
			Assert.pass();
			return;
		}

		var read = application.frameOptions;
		read.idleFrameRate = 3;
		Assert.notEquals(3, application.frameOptions.idleFrameRate, "changing the options read changed the application's");
		application.frameOptions = read;
		Assert.equals(3, application.frameOptions.idleFrameRate, "setting the options read again with a change didn't apply it");
	}

	#if (lime_cffi && !macro && desktop)
	// TimePrecision.MILLISECOND keeps frame timing in whole milliseconds, as before 8.4, so the time between updates
	// is whole milliseconds. The default reads the performance counter, and gives fractions
	@:timeout(20000)
	public function testMillisecondPrecisionTimesUpdatesInWholeMilliseconds(async:Async):Void
	{
		var application = Application.current;

		collectDeltas(TimePrecision.MILLISECOND, 30, function(whole)
		{
			var fractional = [for (delta in whole) if (delta != Math.ffloor(delta)) delta];
			Assert.equals(0, fractional.length, "with TimePrecision.MILLISECOND, the time between updates had fractions: " + fractional.slice(0, 8).join(", "));

			collectDeltas(TimePrecision.HIGH_RESOLUTION, 30, function(precise)
			{
				var fractions = [for (delta in precise) if (delta != Math.ffloor(delta)) delta];
				Assert.isTrue(fractions.length > 0, "with TimePrecision.HIGH_RESOLUTION, every time between updates was whole milliseconds: " + precise.slice(0, 8).join(", "));
				async.done();
			});
		});
	}

	/** The frameDeltaTime of `count` updates at a precision, after two to let it take effect **/
	private function collectDeltas(precision:TimePrecision, count:Int, done:Array<Float>->Void):Void
	{
		var application = Application.current;
		application.frameOptions = {timePrecision: precision};

		var skipped = 0;
		var deltas:Array<Float> = [];
		function listener(_:Int):Void
		{
			if (skipped < 2)
			{
				skipped++;
				return;
			}
			deltas.push(application.frameDeltaTime);
			if (deltas.length >= count)
			{
				application.onUpdate.remove(listener);
				done(deltas);
			}
		}
		application.onUpdate.add(listener);
	}
	#end
}
