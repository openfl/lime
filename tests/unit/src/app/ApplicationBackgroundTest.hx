package app;

import lime.app.Application;
import utest.Assert;
import utest.Async;
import utest.Test;

/**
	An application going to the background draws nothing more (#1337).

	iOS ends an application that draws once it is in the background. SDL sends the event as the
	application goes, and asks for it to be taken in an event watch, which it calls as it sends
	it, as the queue may not be read before the application is suspended. The events are pushed
	here as SDL sends them, during a frame's update, which a watch hears at once and the queue
	only at the next update, so that frame must not be drawn.
**/
class ApplicationBackgroundTest extends Test
{
	private static inline var SDL_APP_WILLENTERBACKGROUND = 0x103;
	private static inline var SDL_APP_DIDENTERFOREGROUND = 0x106;

	public function new()
	{
		super();
	}

	#if (lime_cffi && !macro)
	/** The first tests of a run start before the application has made its window **/
	public function setup(async:Async):Void
	{
		async.setTimeout(10000);
		var wait:Void->Void = null;
		wait = function()
		{
			if (Application.current != null && Application.current.window != null) async.done();
			else haxe.Timer.delay(wait, 50);
		};
		wait();
	}

	@:timeout(5000)
	public function testAFrameUnderwayAsTheApplicationGoesToTheBackgroundDrawsNothing(async:Async):Void
	{
		var application = Application.current;
		var window = application.window;
		var updates = 0;
		var renders = 0;
		var pushedIn = -1;
		var drawnWhileGoing = false;
		var drawnAfter = 0;
		var firstDrawnAfter = -1;
		var deactivated = -1;
		var activated = -1;
		var finished = false;

		var onDeactivate = function() deactivated = updates;
		var onActivate = function() activated = updates;

		// A second window, as each window hears these, where they went to the window the last window event was for
		var second:lime.ui.Window = null;
		var secondDeactivated = false;
		var secondActivated = false;
		#if desktop
		second = application.createWindow({width: 64, height: 48, title: "ApplicationBackgroundTest"});
		if (second != null)
		{
			second.onDeactivate.add(function() secondDeactivated = true);
			second.onActivate.add(function() secondActivated = true);
		}
		#end
		var onUpdate:Int->Void = null;
		var onRender:lime.graphics.RenderContext->Void = null;
		var timer = new haxe.Timer(20);

		var finish = function(failure:String)
		{
			if (finished) return;
			finished = true;
			timer.stop();
			application.onUpdate.remove(onUpdate);
			window.onRender.remove(onRender);
			window.onDeactivate.remove(onDeactivate);
			window.onActivate.remove(onActivate);
			if (second != null) second.close();
			if (failure != null) Assert.fail(failure);
			async.done();
		};

		onUpdate = function(_)
		{
			updates++;
			// Once the window has drawn, so a frame not drawn is one the background held back
			if (pushedIn >= 0 || renders == 0) return;
			pushedIn = updates;
			// Gone and back in this update, as an application the user switches away from and back to at once
			if (!push(SDL_APP_WILLENTERBACKGROUND) || !push(SDL_APP_DIDENTERFOREGROUND))
			{
				finish("the background events could not be pushed");
			}
		};

		onRender = function(_)
		{
			renders++;
			if (pushedIn < 0) return;
			if (updates == pushedIn) drawnWhileGoing = true;
			else
			{
				if (drawnAfter == 0) firstDrawnAfter = updates;
				drawnAfter++;
			}
		};

		application.onUpdate.add(onUpdate);
		window.onRender.add(onRender);
		window.onDeactivate.add(onDeactivate);
		window.onActivate.add(onActivate);

		var began = haxe.Timer.stamp();
		timer.run = function()
		{
			if (finished) return;
			application.requestFrame();
			var waited = haxe.Timer.stamp() - began;

			if (renders == 0 && waited > 1)
			{
				trace("The window drew no frame here, so what the background holds back was not tested");
				Assert.pass();
				finish(null);
			}
			else if (drawnAfter > 0)
			{
				var seen = " (pushed in update " + pushedIn + ", deactivated in " + deactivated + ", activated in " + activated
					+ ", first drawn again in " + firstDrawnAfter + ")";
				Assert.isFalse(drawnWhileGoing, "the frame whose update the application went to the background in was drawn" + seen);
				Assert.isTrue(deactivated >= 0, "the window wasn't deactivated as the application went to the background" + seen);
				Assert.isTrue(activated >= 0, "the window wasn't activated as the application came back" + seen);
				if (second != null)
				{
					Assert.isTrue(secondDeactivated, "a second window wasn't deactivated as the application went to the background" + seen);
					Assert.isTrue(secondActivated, "a second window wasn't activated as the application came back" + seen);
				}
				finish(null);
			}
			else if (waited > 3)
			{
				finish("frames didn't come back after the application did: deactivated " + deactivated + ", activated " + activated
					+ ", the frame it went in drawn " + drawnWhileGoing);
			}
		};

		application.requestFrame();
	}

	/** Pushes one of SDL's application events, as SDL sends it **/
	private static function push(type:Int):Bool
	{
		return @:privateAccess lime._internal.backend.native.NativeCFFI.lime_application_test_push_event(type, 0, 0, 0, 0.0, 0.0, 0.0, "");
	}
	#end
}
