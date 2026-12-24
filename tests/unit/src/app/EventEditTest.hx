package app;

import lime.app.Event;
import utest.Assert;
import utest.Test;

/**
	Events whose listeners add and remove several listeners as they run: each listener left still runs, once, in order.
**/
class EventEditTest extends Test
{
	private var event:Event<Void->Void>;
	private var calls:Array<String>;

	public function new()
	{
		super();
	}

	public function setup():Void
	{
		event = new Event<Void->Void>();
		calls = [];
	}

	public function testAListenerThatRemovesSeveralBeforeItIsFollowedByTheNext():Void
	{
		for (removed in 1...4)
		{
			setup();
			var before = [for (i in 0...3) listener("before" + i)];
			for (l in before) event.add(l);
			event.add(function()
			{
				calls.push("remover");
				for (i in 0...removed) event.remove(before[i]);
			});
			event.add(listener("next"));
			event.add(listener("last"));

			event.dispatch();
			Assert.equals("before0,before1,before2,remover,next,last", calls.join(","), removed + " removed");
		}
	}

	public function testAOnceListenerThatRemovesSeveralBeforeItIsFollowedByTheNext():Void
	{
		for (removed in 1...4)
		{
			setup();
			var before = [for (i in 0...3) listener("before" + i)];
			for (l in before) event.add(l);
			event.add(function()
			{
				calls.push("remover");
				for (i in 0...removed) event.remove(before[i]);
			}, true);
			event.add(listener("next"));
			event.add(listener("last"));

			event.dispatch();
			Assert.equals("before0,before1,before2,remover,next,last", calls.join(","), removed + " removed");
		}
	}

	public function testAListenerThatRemovesOneAndAddsAnotherIsFollowedByTheNext():Void
	{
		// As many listeners after as before, with each in another place
		var first = listener("first");
		event.add(first);
		event.add(function()
		{
			calls.push("changer");
			event.remove(first);
			event.add(listener("added"));
		});
		event.add(listener("next"));

		event.dispatch();
		Assert.equals("first,changer,next,added", calls.join(","));
	}

	public function testAListenerThatRemovesTheNextOnesSkipsOnlyThose():Void
	{
		var second = listener("second");
		var third = listener("third");
		event.add(function()
		{
			calls.push("first");
			event.remove(second);
			event.remove(third);
		});
		event.add(second);
		event.add(third);
		event.add(listener("fourth"));

		event.dispatch();
		Assert.equals("first,fourth", calls.join(","));
	}

	public function testAOnceListenerThatAddsItselfTwiceRunsTwiceInTheNextDispatch():Void
	{
		var again = true;
		var once:Void->Void = null;
		once = function()
		{
			calls.push("once");
			if (again)
			{
				again = false;
				event.add(once, true);
				event.add(once, true);
			}
		};
		event.add(once, true);
		event.add(listener("other"));

		event.dispatch();
		Assert.equals("once,other", calls.join(","), "the dispatch it ran in");

		calls = [];
		event.dispatch();
		Assert.equals("other,once,once", calls.join(","), "the next dispatch");

		calls = [];
		event.dispatch();
		Assert.equals("other", calls.join(","), "the one after");
	}

	public function testAOnceListenerThatAddsItselfAgainLetsOneAddedWithItRun():Void
	{
		var added = listener("added");
		var again = true;
		var once:Void->Void = null;
		once = function()
		{
			calls.push("once");
			if (again)
			{
				again = false;
				event.add(once, true);
				event.add(added);
			}
		};
		event.add(once, true);

		event.dispatch();
		Assert.equals("once,added", calls.join(","));
	}

	private function listener(name:String):Void->Void
	{
		return function() calls.push(name);
	}
}
