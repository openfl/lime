package lime.text.harfbuzz;

#if (!lime_doc_gen || lime_harfbuzz)
/**
	An OpenType feature for `HB.shape()` to turn on or off, or set, over a
	range of the buffer's clusters.
**/
class HBFeature
{
	/**
		The feature's four-letter tag, such as `"liga"`, `"kern"` or `"smcp"`.
		A shorter tag is padded with spaces, as HarfBuzz pads it.
	**/
	public var tag:String;

	/**
		The value to set the feature to: 0 turns it off, 1 turns it on, and
		features with alternates take the alternate's number.
	**/
	public var value:Int;

	/**
		The first cluster the feature applies to.
	**/
	public var start:Int;

	/**
		The cluster after the last one the feature applies to, or -1 for the
		end of the buffer.
	**/
	public var end:Int;

	public function new(tag:String = null, value:Int = 1, start:Int = 0, end:Int = -1)
	{
		this.tag = tag;
		this.value = value;
		this.start = start;
		this.end = end;
	}
}
#end
