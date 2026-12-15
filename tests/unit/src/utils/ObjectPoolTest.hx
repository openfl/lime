package utils;

import lime.utils.ObjectPool;
import utest.Assert;
import utest.Test;

/**
	A pool hands out objects with `get()`, which become active, and takes them
	back with `release()`, which leaves them inactive until handed out again.
	Where the docs are silent, an object is taken to be either active, inactive
	or not in the pool at all, so it is never counted, or handed out, twice.
**/
class ObjectPoolTest extends Test
{
	private var created:Int;
	private var made:Array<PooledObject>;

	public function new()
	{
		super();
	}

	private var throwErrors:Bool;

	public function setup():Void
	{
		created = 0;
		made = [];

		// Debug builds report a release of what isn't an active member as an error, which Log throws, so the tests,
		// which look at what release() does after it, have it printed instead
		throwErrors = lime.utils.Log.throwErrors;
		lime.utils.Log.throwErrors = false;
	}

	public function teardown():Void
	{
		lime.utils.Log.throwErrors = throwErrors;
	}

	public function testGetCreatesObjectsThatAreActive():Void
	{
		var pool = newPool();
		var first = pool.get();
		var second = pool.get();

		Assert.notNull(first);
		Assert.notNull(second);
		Assert.notEquals(first, second);
		Assert.equals(2, created);
		Assert.equals(2, pool.activeObjects);
		Assert.equals(0, pool.inactiveObjects);
	}

	public function testReleasedObjectsAreHandedOutAgain():Void
	{
		var pool = newPool();
		var object = pool.get();

		pool.release(object);
		Assert.equals(0, pool.activeObjects);
		Assert.equals(1, pool.inactiveObjects);

		Assert.equals(object, pool.get());
		Assert.equals(1, created, "an inactive object was there to reuse");
		Assert.equals(1, pool.activeObjects);
		Assert.equals(0, pool.inactiveObjects);
	}

	public function testReleaseCleansTheObject():Void
	{
		var cleaned:Array<PooledObject> = [];
		var pool = new ObjectPool<PooledObject>(createObject, function(object) cleaned.push(object));
		var object = pool.get();

		Assert.same([], cleaned, "an object was cleaned before it was released");
		pool.release(object);
		Assert.equals(1, cleaned.length);
		Assert.equals(object, cleaned[0]);
	}

	public function testCreateAndCleanCanBeReplaced():Void
	{
		var pool = new ObjectPool<PooledObject>();
		var cleaned = 0;

		pool.create = createObject;
		pool.clean = function(object) cleaned++;

		var object = pool.get();
		Assert.notNull(object);
		Assert.equals(1, created);

		pool.release(object);
		Assert.equals(1, cleaned);
	}

	public function testSizeLimitsTheObjectsHandedOut():Void
	{
		var pool = newPool(2);
		var first = pool.get();
		var second = pool.get();

		Assert.equals(2, pool.size);
		Assert.isNull(pool.get(), "a full pool handed out a third object");
		Assert.equals(2, created);
		Assert.equals(2, pool.activeObjects);

		pool.release(first);
		Assert.equals(first, pool.get());
		Assert.equals(2, created);
	}

	public function testRaisingTheSizeAllowsMoreObjects():Void
	{
		var pool = newPool(1);
		pool.get();
		Assert.isNull(pool.get());

		pool.size = 2;
		Assert.equals(2, pool.size);
		Assert.notNull(pool.get());
		Assert.equals(2, pool.activeObjects);
	}

	public function testLoweringTheSizeDropsInactiveObjects():Void
	{
		var pool = newPool();
		var objects = [pool.get(), pool.get(), pool.get()];

		for (object in objects)
		{
			pool.release(object);
		}

		Assert.equals(3, pool.inactiveObjects);

		pool.size = 1;
		Assert.equals(1, pool.size);
		Assert.equals(1, pool.inactiveObjects);
		Assert.equals(0, pool.activeObjects);
	}

	public function testAddedObjectsAreHandedOutWithoutCreatingAny():Void
	{
		var pool = newPool();
		var object = new PooledObject(-1);

		pool.add(object);
		Assert.equals(0, pool.activeObjects);
		Assert.equals(1, pool.inactiveObjects);

		Assert.equals(object, pool.get());
		Assert.equals(0, created);
		Assert.equals(1, pool.activeObjects);
	}

	public function testAddingAnObjectTwiceCountsItOnce():Void
	{
		var pool = newPool();
		var object = new PooledObject(-1);

		pool.add(object);
		pool.add(object);
		Assert.equals(1, pool.inactiveObjects);

		Assert.equals(object, pool.get());
		Assert.notEquals(object, pool.get(), "an object added twice was handed out twice");
	}

	public function testRemovedInactiveObjectsAreNotHandedOut():Void
	{
		var pool = newPool();
		var object = pool.get();
		pool.release(object);

		pool.remove(object);
		Assert.equals(0, pool.activeObjects);
		Assert.equals(0, pool.inactiveObjects);

		var next = pool.get();
		Assert.notEquals(object, next);
		Assert.equals(2, created);
	}

	public function testRemovedActiveObjectsAreNoLongerCounted():Void
	{
		var pool = newPool();
		var object = pool.get();

		pool.remove(object);
		Assert.equals(0, pool.activeObjects);
		Assert.equals(0, pool.inactiveObjects);

		// It no longer belongs to the pool, so it can't be released back
		pool.release(object);
		Assert.equals(0, pool.activeObjects);
		Assert.equals(0, pool.inactiveObjects);
	}

	public function testRemovingFreesRoomInAFullPool():Void
	{
		var pool = newPool(1);
		var object = pool.get();

		pool.remove(object);
		Assert.notNull(pool.get(), "a pool of one stayed full after its object was removed");
	}

	public function testClearEmptiesThePool():Void
	{
		var pool = newPool();
		var active = pool.get();
		var inactive = pool.get();
		pool.release(inactive);

		pool.clear();
		Assert.equals(0, pool.activeObjects);
		Assert.equals(0, pool.inactiveObjects);

		var next = pool.get();
		Assert.notEquals(active, next);
		Assert.notEquals(inactive, next);
		Assert.equals(3, created);
	}

	public function testReleasingTwiceCountsTheObjectOnce():Void
	{
		var pool = newPool();
		var object = pool.get();

		pool.release(object);
		pool.release(object);
		Assert.equals(0, pool.activeObjects);
		Assert.equals(1, pool.inactiveObjects);

		var first = pool.get();
		var second = pool.get();
		Assert.notEquals(first, second, "an object released twice was handed out twice");
	}

	public function testReleasingTwiceCleansOnce():Void
	{
		var cleaned = 0;
		var pool = new ObjectPool<PooledObject>(createObject, function(object) cleaned++);
		var object = pool.get();

		pool.release(object);
		pool.release(object);
		Assert.equals(1, cleaned);
	}

	public function testReleasingAnObjectFromElsewhereIsIgnored():Void
	{
		var pool = newPool();
		var stranger = new PooledObject(-1);

		pool.release(stranger);
		Assert.equals(0, pool.activeObjects);
		Assert.equals(0, pool.inactiveObjects);
		Assert.notEquals(stranger, pool.get());
	}

	public function testAPoolWithoutACreateFunctionHandsOutNothing():Void
	{
		var pool = new ObjectPool<PooledObject>();

		Assert.isNull(pool.get());
		Assert.equals(0, pool.activeObjects);
		Assert.equals(0, pool.inactiveObjects);
	}

	public function testAPoolWithoutAnyFunctionsStillTakesObjectsBack():Void
	{
		var pool = new ObjectPool<PooledObject>();
		var object = new PooledObject(-1);

		pool.add(object);
		Assert.equals(object, pool.get());

		pool.release(object);
		Assert.equals(0, pool.activeObjects);
		Assert.equals(1, pool.inactiveObjects);
	}

	public function testGetDoesNotCountAnObjectThatCreateDidNotMake():Void
	{
		var calls = 0;
		var pool = new ObjectPool<PooledObject>(function()
		{
			calls++;
			return null;
		});

		Assert.isNull(pool.get());
		Assert.isNull(pool.get());
		Assert.equals(2, calls);
		Assert.equals(0, pool.activeObjects);
		Assert.equals(0, pool.inactiveObjects);
	}

	public function testReleasingNullIsIgnored():Void
	{
		var pool = newPool();
		var object = pool.get();

		pool.release(null);
		Assert.equals(1, pool.activeObjects);
		Assert.equals(0, pool.inactiveObjects);
		Assert.notNull(object);
	}

	public function testRemovingNullOrAStrangerChangesNothing():Void
	{
		var pool = newPool();
		var active = pool.get();
		var inactive = pool.get();
		pool.release(inactive);

		pool.remove(null);
		pool.remove(new PooledObject(-1));
		Assert.equals(1, pool.activeObjects);
		Assert.equals(1, pool.inactiveObjects);
		Assert.notNull(active);
	}

	public function testReleasingInTheFirstTwoSlotsAndBeyondKeepsEveryObject():Void
	{
		var pool = newPool();
		var objects = [for (i in 0...5) pool.get()];

		for (object in objects)
		{
			pool.release(object);
		}

		Assert.equals(5, pool.inactiveObjects);

		var handedOut = [for (i in 0...5) pool.get()];

		Assert.equals(5, created, "an inactive object was left behind");
		Assert.equals(5, pool.activeObjects);
		Assert.equals(0, pool.inactiveObjects);

		for (object in objects)
		{
			Assert.contains(object, handedOut);
		}
	}

	public function testTwoReleasedObjectsAreBothHandedOutAgain():Void
	{
		var pool = newPool();
		var first = pool.get();
		var second = pool.get();

		pool.release(first);
		pool.release(second);

		var handedOut = [pool.get(), pool.get()];

		Assert.equals(2, created);
		Assert.contains(first, handedOut);
		Assert.contains(second, handedOut);
		Assert.equals(0, pool.inactiveObjects);
	}

	public function testRemovingInactiveObjectsFromEachPlaceKeepsTheRest():Void
	{
		var pool = newPool();
		var objects = [for (i in 0...5) pool.get()];

		for (object in objects)
		{
			pool.release(object);
		}

		// The first two released are kept apart from the rest
		pool.remove(objects[1]);
		Assert.equals(4, pool.inactiveObjects);
		pool.remove(objects[3]);
		Assert.equals(3, pool.inactiveObjects);
		Assert.equals(0, pool.activeObjects);

		var handedOut = [pool.get(), pool.get(), pool.get()];

		Assert.equals(5, created);
		Assert.contains(objects[0], handedOut);
		Assert.contains(objects[2], handedOut);
		Assert.contains(objects[4], handedOut);
	}

	public function testReleaseOfAnObjectThatFitsNoMoreRemovesItFromThePool():Void
	{
		var pool = newPool(3);
		var objects = [pool.get(), pool.get(), pool.get()];

		pool.size = 1;

		pool.release(objects[0]);
		Assert.equals(2, pool.activeObjects);
		Assert.equals(0, pool.inactiveObjects, "a pool over its size kept an object");

		pool.release(objects[1]);
		Assert.equals(1, pool.activeObjects);
		Assert.equals(0, pool.inactiveObjects, "a pool at its size kept an object");

		pool.release(objects[2]);
		Assert.equals(0, pool.activeObjects);
		Assert.equals(1, pool.inactiveObjects);

		// An object that was let go is not a member any more, so it can be added again
		pool.add(objects[0]);
		Assert.equals(2, pool.inactiveObjects);
	}

	public function testLoweringTheSizeDropsOnlyAsManyAsItMust():Void
	{
		var pool = newPool();
		var objects = [for (i in 0...3) pool.get()];

		for (object in objects)
		{
			pool.release(object);
		}

		pool.size = 2;
		Assert.equals(2, pool.inactiveObjects);

		pool.size = 2;
		Assert.equals(2, pool.inactiveObjects);
	}

	public function testLoweringTheSizeDropsTheObjectsThatWereReleasedFirst():Void
	{
		var pool = newPool();
		var objects = [for (i in 0...5) pool.get()];

		for (object in objects)
		{
			pool.release(object);
		}

		pool.size = 2;
		Assert.equals(2, pool.size);
		Assert.equals(2, pool.inactiveObjects);

		// The ones dropped are no longer members, so they can be added again
		pool.add(objects[0]);
		pool.add(objects[1]);
		pool.add(objects[2]);
		Assert.equals(5, pool.inactiveObjects);

		// The ones kept still are, so adding them changes nothing
		pool.add(objects[3]);
		pool.add(objects[4]);
		Assert.equals(5, pool.inactiveObjects);
	}

	public function testLoweringTheSizeKeepsTheObjectReleasedLast():Void
	{
		var pool = newPool();
		var objects = [for (i in 0...4) pool.get()];

		for (object in objects)
		{
			pool.release(object);
		}

		pool.size = 1;
		Assert.equals(1, pool.inactiveObjects);
		Assert.equals(objects[3], pool.get());
	}

	public function testLoweringTheSizeBelowTheActiveObjectsDropsAllInactiveOnes():Void
	{
		var pool = newPool();
		var active = [pool.get(), pool.get(), pool.get()];
		var inactive = pool.get();
		pool.release(inactive);

		pool.size = 2;
		Assert.equals(3, pool.activeObjects);
		Assert.equals(0, pool.inactiveObjects);
		Assert.notNull(active[0]);
	}

	public function testLoweringTheSizeWhenTheFirstObjectWasHandedOutDropsTheSecond():Void
	{
		var pool = newPool();
		var first = pool.get();
		var second = pool.get();

		pool.release(first);
		pool.release(second);
		Assert.equals(first, pool.get());

		pool.size = 1;
		Assert.equals(1, pool.activeObjects);
		Assert.equals(0, pool.inactiveObjects);
	}

	public function testRaisingTheSizeCreatesInactiveObjects():Void
	{
		var pool = newPool();
		pool.size = 3;

		Assert.equals(3, created);
		Assert.equals(0, pool.activeObjects);
		Assert.equals(3, pool.inactiveObjects);

		pool.get();
		Assert.equals(3, created);

		pool.size = 5;
		Assert.equals(5, created);
		Assert.equals(1, pool.activeObjects);
		Assert.equals(4, pool.inactiveObjects);
	}

	public function testRaisingTheSizeToWhatThePoolHoldsCreatesNothing():Void
	{
		var pool = newPool();
		pool.get();

		pool.size = 1;
		Assert.equals(1, created);
		Assert.equals(0, pool.inactiveObjects);
	}

	public function testObjectsMadeByRaisingTheSizeAreInactiveMembers():Void
	{
		var pool = newPool();
		pool.size = 2;

		// An object nobody has taken out can't be released
		pool.release(made[0]);
		Assert.equals(0, pool.activeObjects);
		Assert.equals(2, pool.inactiveObjects);
	}

	public function testRaisingTheSizeStopsWhenCreateMakesNothing():Void
	{
		var calls = 0;
		var pool = new ObjectPool<PooledObject>(function()
		{
			calls++;
			return null;
		});

		pool.size = 3;
		Assert.equals(1, calls);
		Assert.equals(0, pool.inactiveObjects);
		Assert.equals(3, pool.size);
	}

	public function testSettingTheSizeToNullRemovesTheLimit():Void
	{
		var pool = newPool(1);
		var object = pool.get();
		pool.release(object);

		pool.size = null;
		Assert.isNull(pool.size);
		Assert.equals(1, pool.inactiveObjects);

		pool.get();
		Assert.notNull(pool.get());
		Assert.notNull(pool.get());
		Assert.equals(3, pool.activeObjects);
	}

	public function testLoweringTheSizeByManyDropsEveryInactiveObjectItMust():Void
	{
		var pool = newPool();
		var objects = [for (i in 0...5) pool.get()];

		for (object in objects)
		{
			pool.release(object);
		}

		pool.size = 1;
		Assert.equals(1, pool.inactiveObjects);

		// Four were dropped, so they are no longer members and can be added
		for (i in 0...4)
		{
			pool.add(made[i]);
		}

		Assert.equals(5, pool.inactiveObjects, "an object that should have been dropped is still a member");
	}

	public function testLoweringTheSizeWithOnlyTheSecondPlaceFilledDropsTheRightObjects():Void
	{
		var pool = newPool();
		var objects = [for (i in 0...3) pool.get()];

		for (object in objects)
		{
			pool.release(object);
		}

		// Two come out and one goes back, which leaves one in each of the first place and the rest
		var taken = [pool.get(), pool.get()];
		pool.release(taken[0]);
		Assert.equals(2, pool.inactiveObjects);

		pool.size = 1;
		Assert.equals(1, pool.activeObjects);
		Assert.equals(0, pool.inactiveObjects);

		// Both the inactive ones were dropped, so they can be added again
		pool.add(taken[0]);
		pool.add(made[2]);
		Assert.equals(2, pool.inactiveObjects, "an object that should have been dropped is still a member");
	}

	private function newPool(size:Null<Int> = null):ObjectPool<PooledObject>
	{
		return new ObjectPool<PooledObject>(createObject, null, size);
	}

	private function createObject():PooledObject
	{
		var object = new PooledObject(created++);
		made.push(object);
		return object;
	}
}

private class PooledObject
{
	public var id:Int;

	public function new(id:Int)
	{
		this.id = id;
	}

	public function toString():String
	{
		return "PooledObject " + id;
	}
}
