package app;

import lime.app.Application;
import lime.app.BusyWaitMode;
import lime.app.FrameProfile;
import lime.app.VSyncMode;
import lime.ui.WindowAttributes;
import utest.Assert;
import utest.Test;

/**
	The frame timing an application starts with: what the attributes of its first window ask for, which are those of
	`<window />` in project.xml, together with what its code set before that window was made, such as in the
	constructor of its main class.
**/
@:access(lime.app.Application)
class FrameConfigurationTest extends Test
{
	private var application:Application;

	public function new()
	{
		super();
	}

	// An application that has made no window. It has no backend either, as a second one would be the process's own
	public function setup():Void
	{
		application = Type.createEmptyInstance(Application);
		application.__frameRate = 60;
		application.__frameConfigured = false;
		application.__frameProfile = FrameProfile.BALANCED;
		application.__vsyncMode = VSyncMode.OFF;
		application.__frameOptions = application.__copyFrameOptions(null);
	}

	private function attributes():WindowAttributes
	{
		return {
			frameRate: 144,
			frameProfile: FrameProfile.PRECISION,
			frameOptions: {backgroundFrameRate: 5, busyWait: BusyWaitMode.OFF},
			context: {vsyncMode: VSyncMode.ADAPTIVE}
		};
	}

	public function testTheFirstWindowsAttributesSetTheFrameTiming():Void
	{
		// The window asks for these as it is made, before they are the application's
		Assert.equals(144.0, application.__resolveFrameRate(attributes()));
		Assert.equals(VSyncMode.ADAPTIVE, application.__resolveVSyncMode(attributes()));

		application.__seedFrameConfiguration(attributes());

		Assert.equals(144.0, application.__getFrameRate());
		Assert.equals(FrameProfile.PRECISION, application.frameProfile);
		Assert.equals(VSyncMode.ADAPTIVE, application.vsyncMode);
		Assert.equals(5.0, application.frameOptions.backgroundFrameRate);
		Assert.equals(BusyWaitMode.OFF, application.frameOptions.busyWait);
		Assert.equals(0.0, application.frameOptions.idleFrameRate, "an option the window leaves out");
	}

	public function testALaterWindowLeavesTheFrameTimingAlone():Void
	{
		application.__seedFrameConfiguration({frameRate: 30});
		application.__seedFrameConfiguration(attributes());

		Assert.equals(30.0, application.__getFrameRate());
		Assert.equals(30.0, application.__resolveFrameRate(attributes()));
		Assert.equals(FrameProfile.BALANCED, application.frameProfile);
		Assert.equals(VSyncMode.OFF, application.vsyncMode);
		Assert.equals(30.0, application.frameOptions.backgroundFrameRate);
	}

	public function testAWindowWithNoTimingKeepsTheDefaults():Void
	{
		application.__seedFrameConfiguration({context: null, frameOptions: null, frameProfile: null});

		Assert.equals(60.0, application.__getFrameRate());
		Assert.equals(FrameProfile.BALANCED, application.frameProfile);
		Assert.equals(VSyncMode.OFF, application.vsyncMode);
		Assert.equals(30.0, application.frameOptions.backgroundFrameRate);
	}

	public function testVSyncAsAFlagTurnsItOn():Void
	{
		application.__seedFrameConfiguration({context: {vsync: true}});
		Assert.equals(VSyncMode.ON, application.vsyncMode);

		setup();
		application.__seedFrameConfiguration({context: {vsync: false}});
		Assert.equals(VSyncMode.OFF, application.vsyncMode);

		setup();
		application.__seedFrameConfiguration({context: {vsync: true, vsyncMode: VSyncMode.ADAPTIVE}});
		Assert.equals(VSyncMode.ADAPTIVE, application.vsyncMode, "the mode over the flag");
	}

	public function testAProfileSetBeforeTheFirstWindowKeepsTheRestOfItsAttributes():Void
	{
		application.frameProfile = FrameProfile.LOW_ENERGY;
		Assert.equals(144.0, application.__resolveFrameRate(attributes()), "the frame rate the window is made with");
		Assert.equals(VSyncMode.ADAPTIVE, application.__resolveVSyncMode(attributes()), "the vsync mode the window is made with");
		application.__seedFrameConfiguration(attributes());

		Assert.equals(FrameProfile.LOW_ENERGY, application.frameProfile, "what the code set");
		Assert.equals(144.0, application.__getFrameRate());
		Assert.equals(VSyncMode.ADAPTIVE, application.vsyncMode);
		Assert.equals(5.0, application.frameOptions.backgroundFrameRate);
	}

	public function testVSyncSetBeforeTheFirstWindowKeepsTheRestOfItsAttributes():Void
	{
		application.vsyncMode = VSyncMode.ON;
		application.__seedFrameConfiguration(attributes());

		Assert.equals(VSyncMode.ON, application.vsyncMode, "what the code set");
		Assert.equals(144.0, application.__getFrameRate());
		Assert.equals(FrameProfile.PRECISION, application.frameProfile);
		Assert.equals(5.0, application.frameOptions.backgroundFrameRate);
	}

	public function testOptionsSetBeforeTheFirstWindowKeepTheRestOfItsAttributes():Void
	{
		application.frameOptions = {idleFrameRate: 2};
		application.frameOptions = {backgroundFrameRate: 12};
		application.__seedFrameConfiguration(attributes());

		Assert.equals(2.0, application.frameOptions.idleFrameRate, "what the code set first");
		Assert.equals(12.0, application.frameOptions.backgroundFrameRate, "what the code set then");
		Assert.equals(BusyWaitMode.OFF, application.frameOptions.busyWait, "an option only the window has");
		Assert.equals(144.0, application.__getFrameRate());
		Assert.equals(FrameProfile.PRECISION, application.frameProfile);
		Assert.equals(VSyncMode.ADAPTIVE, application.vsyncMode);
	}

	public function testConfiguringTheTimingBeforeTheFirstWindowSetsWhatItIsGiven():Void
	{
		application.configureFrameTiming(FrameProfile.UNCAPPED);
		application.__seedFrameConfiguration(attributes());
		Assert.equals(FrameProfile.UNCAPPED, application.frameProfile);
		Assert.equals(144.0, application.__getFrameRate());
		Assert.equals(VSyncMode.ADAPTIVE, application.vsyncMode);

		setup();
		application.configureFrameTiming(FrameProfile.UNCAPPED, {busyWait: BusyWaitMode.ON}, VSyncMode.OFF);
		application.__seedFrameConfiguration(attributes());
		Assert.equals(BusyWaitMode.ON, application.frameOptions.busyWait);
		Assert.equals(5.0, application.frameOptions.backgroundFrameRate);
		Assert.equals(VSyncMode.OFF, application.vsyncMode);
	}
}
