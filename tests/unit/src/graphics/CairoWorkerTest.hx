package graphics;

#if ((cpp || hl) && lime_cffi && lime_cairo && !macro)
import graphics.CairoFixture.*;
import lime.graphics.cairo.Cairo;
import lime.graphics.cairo.CairoFormat;
import lime.graphics.cairo.CairoImageSurface;
import lime.graphics.cairo.CairoPattern;
import system.CollectorWait;
#end
import utest.Assert;
import utest.Test;

/**
	Drawing with Cairo away from the main thread, on C++ and HashLink.

	A worker drawing into a large surface shouldn't hold a collection on the main thread up until the
	drawing is done: each drawing call tells the collector it is blocking, as decoding and encoding an
	image do. Each test gives one call enough pixels to take a good deal longer than a collection.
**/
class CairoWorkerTest extends Test
{
	#if ((cpp || hl) && lime_cffi && lime_cairo && !macro)
	private static inline var SIZE = 4096;
	// A call shorter than this can't be told from a collection that waited for it
	private static inline var LONG_ENOUGH = 0.02;
	#end

	public function new()
	{
		super();
	}

	#if ((cpp || hl) && lime_cffi && lime_cairo && !macro)
	public function testTheCollectorRunsWhileAWorkerPaints():Void
	{
		var fixture = new CairoFixture(SIZE, SIZE);
		var gradient = CairoPattern.createRadial(SIZE / 2, SIZE / 2, 0, SIZE / 2, SIZE / 2, SIZE / 2);
		gradient.addColorStopRGB(0, 1, 0, 0);
		gradient.addColorStopRGB(1, 0, 0, 1);
		fixture.cairo.source = gradient;

		var result = CollectorWait.collectDuring(function()
		{
			fixture.cairo.paint();
		});

		assertCollectorRan(result, "Painting a gradient on a worker");
		fixture.assertPixel(RED, SIZE >> 1, SIZE >> 1, 8, "the gradient's centre");
	}

	public function testTheCollectorRunsWhileAWorkerFills():Void
	{
		var fixture = new CairoFixture(SIZE, SIZE);
		var cairo = fixture.cairo;
		cairo.setSourceRGB(0, 1, 0);

		// A star of many thin spikes over the whole surface, antialiased
		var spikes = 2000;
		var centre = SIZE / 2;
		cairo.moveTo(centre + centre, centre);
		for (i in 1...spikes * 2)
		{
			var angle = Math.PI * i / spikes;
			var radius = i % 2 == 0 ? centre : centre / 4;
			cairo.lineTo(centre + radius * Math.cos(angle), centre + radius * Math.sin(angle));
		}
		cairo.closePath();

		var result = CollectorWait.collectDuring(function()
		{
			cairo.fill();
		});

		assertCollectorRan(result, "Filling a path on a worker");
		fixture.assertPixel(GREEN, SIZE >> 1, SIZE >> 1, 0, "inside the star");
	}

	// Each lookup of a Cairo pointer's wrapper read cairoObjects without its lock, while another thread's insert or
	// a finalizer's erase could change the map under it (#2571). Workers make contexts and look up their target,
	// source and group target while this thread collects, so finalizers erase entries as they go. A lookup that
	// meets a change can give null, as on Windows C++ with four workers and not with one, or crash, so the test
	// runs in a copy of the application. It is a race: a copy that comes through shows only that it wasn't seen
	public function testWrapperLookupsOnSeveralThreadsWhileTheCollectorFinalizes():Void
	{
		if (!TestChild.isChild())
		{
			var result = TestChild.run("testWrapperLookupsOnSeveralThreadsWhileTheCollectorFinalizes");
			Assert.equals("ok", result, "in a copy of the application, " + result);
			return;
		}

		var workers = 4;
		var end = haxe.Timer.stamp() + 3;
		var finished = new sys.thread.Deque<{error:String}>();

		for (i in 0...workers)
		{
			sys.thread.Thread.create(function()
			{
				var error:String = null;
				try
				{
					while (error == null && haxe.Timer.stamp() < end)
					{
						var cairo = new Cairo(new CairoImageSurface(CairoFormat.ARGB32, 8, 8));

						for (j in 0...20)
						{
							cairo.pushGroup();
							if (cairo.target == null) error = "target gave null";
							else if (cairo.source == null) error = "source gave null";
							else if (cairo.groupTarget == null) error = "groupTarget gave null";
							cairo.popGroup();
						}
					}
				}
				catch (e:Dynamic)
				{
					error = Std.string(e);
				}
				finished.add({error: error});
			});
		}

		var errors = [];
		var count = 0;
		while (count < workers)
		{
			CairoFixture.collect();
			var result = finished.pop(false);
			if (result != null)
			{
				count++;
				if (result.error != null) errors.push(result.error);
			}
		}

		Assert.equals(0, errors.length, "the workers' lookups: " + errors.join("; "));
	}

	private static function assertCollectorRan(result:CollectorWaitResult, what:String):Void
	{
		Assert.isNull(result.error, what + ": " + result);
		Assert.isTrue(result.workSeconds > LONG_ENOUGH, what + " was too short to tell: " + result);
		Assert.isFalse(result.waited, what + ": " + result);
	}
	#end
}
