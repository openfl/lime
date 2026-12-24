package utils;

import haxe.io.Bytes;
import lime.utils.BytePointer;
import lime.utils.Float32Array;
import lime.utils.Float64Array;
import lime.utils.Int16Array;
import lime.utils.Int32Array;
import lime.utils.Int8Array;
import lime.utils.UInt16Array;
import lime.utils.UInt32Array;
import lime.utils.UInt8Array;
import lime.utils.UInt8ClampedArray;
import utest.Assert;
import utest.Test;

/**
	A `BytePointer` is bytes and a position in them, counted in bytes, whatever it is made from or given to.
**/
class BytePointerTest extends Test
{
	public function new()
	{
		super();
	}

	public function testReadsAndWritesAreFromThePointersPosition():Void
	{
		var bytes = Bytes.ofHex("0011223344556677");
		var pointer = new BytePointer(bytes, 3);

		Assert.equals(0x33, pointer[0]);
		Assert.equals(0x55, pointer[2]);
		pointer[1] = 0xAA;
		Assert.equals("00112233aa556677", bytes.toHex());

		var view = new UInt8Array(4);
		view[2] = 7;
		pointer = view.subarray(1);
		Assert.equals(7, pointer[1]);
	}

	public function testAPointerWithoutBytesReadsZero():Void
	{
		var pointer = new BytePointer();
		Assert.equals(0, pointer[0]);
		pointer[0] = 5;
		Assert.equals(0, pointer[0]);
	}

	// The position was divided by the size of an element in bits, so an array started at or near the first byte
	public function testAnArrayOfAPointerStartsWhereItPoints():Void
	{
		var bytes = Bytes.alloc(32);
		for (i in 0...32) bytes.set(i, i);
		var pointer = new BytePointer(bytes, 8);

		var int8:Int8Array = pointer;
		var uint8:UInt8Array = pointer;
		var clamped:UInt8ClampedArray = pointer;
		var int16:Int16Array = pointer;
		var uint16:UInt16Array = pointer;
		var int32:Int32Array = pointer;
		var uint32:UInt32Array = pointer;

		Assert.equals("8,24", int8[0] + "," + int8.length);
		Assert.equals("8,24", uint8[0] + "," + uint8.length);
		Assert.equals("8,24", clamped[0] + "," + clamped.length);
		Assert.equals(0x0908 + ",12", int16[0] + "," + int16.length);
		Assert.equals(0x0908 + ",12", uint16[0] + "," + uint16.length);
		Assert.equals(0x0B0A0908 + ",6", int32[0] + "," + int32.length);
		Assert.equals(0x0B0A0908 + ",6", (uint32[0] : Int) + "," + uint32.length);

		bytes.setFloat(8, 1.5);
		var float32:Float32Array = pointer;
		Assert.equals("1.5,6", float32[0] + "," + float32.length);
		bytes.setDouble(8, 2.25);
		var float64:Float64Array = pointer;
		Assert.equals("2.25,3", float64[0] + "," + float64.length);
	}

	public function testAnArrayCannotStartWithinAnElement():Void
	{
		Assert.raises(function()
		{
			var array:Int32Array = new BytePointer(Bytes.alloc(16), 2);
		});
	}

	public function testNoPointerGivesNoArray():Void
	{
		var none:BytePointer = null;
		var empty = new BytePointer();

		for (pointer in [none, empty])
		{
			Assert.isNull((pointer : UInt8Array));
			Assert.isNull((pointer : UInt8ClampedArray));
			Assert.isNull((pointer : Float32Array));
		}
	}
}
