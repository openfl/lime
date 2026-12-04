package system;

#if (lime_cffi && !macro && android)
import lime.system.JNI;
#end
import utest.Assert;
import utest.Test;

/**
	Calls from Haxe to Java through `lime.system.JNI`, on Android. The emulator runs CheckJNI, which ends the
	application at a JNI call made with a Java exception pending.
**/
class JNITest extends Test
{
	public function new()
	{
		super();
	}

	#if (lime_cffi && !macro && android)
	// A Java exception from a member method was left pending, where one from a static method is cleared and
	// thrown to Haxe, so the next JNI call ended the application where CheckJNI runs (#2737)
	public function testAJavaExceptionFromAMemberCallIsThrownToHaxeAndCleared():Void
	{
		var list = JNI.createStaticMethod("java/util/ArrayList", "<init>", "()V")();
		var get = JNI.createMemberMethod("java/util/ArrayList", "get", "(I)Ljava/lang/Object;");
		var size = JNI.createMemberMethod("java/util/ArrayList", "size", "()I");

		var thrown = false;

		try
		{
			get(list, 0);
		}
		catch (e:Dynamic)
		{
			thrown = true;
		}

		Assert.isTrue(thrown, "an IndexOutOfBoundsException from ArrayList.get() wasn't thrown to Haxe");
		Assert.equals(0, size(list), "the call after the exception");
	}

	// The same of a static method, which was already thrown to Haxe, before the frame of local references
	// the call pushed was popped, which was then never popped (#2737)
	public function testAJavaExceptionFromAStaticCallIsThrownToHaxeAndCleared():Void
	{
		var parseInt = JNI.createStaticMethod("java/lang/Integer", "parseInt", "(Ljava/lang/String;)I");
		var thrown = false;

		try
		{
			parseInt("Lime");
		}
		catch (e:Dynamic)
		{
			thrown = true;
		}

		Assert.isTrue(thrown, "a NumberFormatException from Integer.parseInt() wasn't thrown to Haxe");
		Assert.equals(42, parseInt("42"), "the call after the exception");
	}
	#end
}
