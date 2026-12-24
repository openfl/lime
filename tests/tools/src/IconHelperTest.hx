import lime.tools.HXProject;
import lime.tools.Icon;
import lime.tools.IconHelper;
import utest.Assert;
import utest.Test;

/**
	Which of a project's icons each size an application needs is drawn from. An icon of the size itself
	comes first. Otherwise it is the smallest that is larger, as one drawn larger than it is blurs, or the
	largest when all are smaller. An icon that gives no size, as an SVG does, is nearly as good as one of the
	size itself. Of two that fit as well, the one with the higher `priority` is used, and of two with the
	same priority, the later one, so a project's icon replaces that of a library it includes.
**/
class IconHelperTest extends Test
{
	public function new()
	{
		super();
	}

	public function testAnIconOfTheSizeIsAMatch():Void
	{
		var icons = [icon("16", 16), icon("32", 32), icon("64", 64)];

		Assert.equals("32", path(IconHelper.findMatch(icons, 32, 32)));
		Assert.isNull(IconHelper.findMatch(icons, 48, 48));
		Assert.isNull(IconHelper.findMatch([], 32, 32));
	}

	public function testBothTheWidthAndTheHeightHaveToMatch():Void
	{
		var icons = [icon("wide", 32, 16), icon("tall", 16, 32)];

		Assert.isNull(IconHelper.findMatch(icons, 32, 32));
		Assert.equals("tall", path(IconHelper.findMatch(icons, 16, 32)));
		Assert.equals("wide", path(IconHelper.findMatch(icons, 32, 16)));
	}

	public function testTheNearestLargerIconIsScaledDown():Void
	{
		var icons = [icon("512", 512), icon("16", 16), icon("64", 64), icon("48", 48), icon("128", 128)];

		// 48 is nearer to 50 than 64 is, and would be drawn larger than it is
		Assert.equals("64", path(IconHelper.findNearestMatch(icons, 50, 50)));
		Assert.equals("512", path(IconHelper.findNearestMatch(icons, 256, 256)));
		Assert.equals("48", path(IconHelper.findNearestMatch(icons, 48, 48)));
	}

	public function testTheLargestIsUsedWhenEveryIconIsSmaller():Void
	{
		Assert.equals("64", path(IconHelper.findNearestMatch([icon("16", 16), icon("64", 64), icon("32", 32)], 128, 128)));
		Assert.isNull(IconHelper.findNearestMatch([], 128, 128));
	}

	public function testAnIconWithoutASizeComesBeforeOneOfAnotherSize():Void
	{
		for (icons in [[icon("svg", 0), icon("512", 512), icon("16", 16)], [icon("512", 512), icon("16", 16), icon("svg", 0)]])
		{
			Assert.equals("svg", path(IconHelper.findNearestMatch(icons, 48, 48)));
			Assert.equals("512", path(IconHelper.findNearestMatch(icons, 512, 512)));
		}
	}

	public function testTheHigherPriorityIsUsedOfTwoThatFitAsWell():Void
	{
		for (icons in [[icon("low", 64, 64, 1), icon("high", 64, 64, 2)], [icon("high", 64, 64, 2), icon("low", 64, 64, 1)]])
		{
			Assert.equals("high", path(IconHelper.findMatch(icons, 64, 64)));
			Assert.equals("high", path(IconHelper.findNearestMatch(icons, 48, 48)));
			Assert.equals("high", path(IconHelper.findNearestMatch(icons, 128, 128)));
		}

		// But not over an icon that fits better
		Assert.equals("64", path(IconHelper.findNearestMatch([icon("64", 64, 64, 1), icon("512", 512, 512, 2)], 48, 48)));
	}

	public function testTheLaterIconIsUsedOfTwoWithTheSamePriority():Void
	{
		var icons = [icon("library", 64), icon("project", 64)];

		Assert.equals("project", path(IconHelper.findMatch(icons, 64, 64)));
		Assert.equals("project", path(IconHelper.findNearestMatch(icons, 48, 48)));
	}

	public function testALayerOfAnAdaptiveIconIsNeverUsed():Void
	{
		var layer = icon("layer", 64);
		layer.adaptive = "foreground";

		Assert.equals("512", path(IconHelper.findNearestMatch([icon("512", 512), layer], 64, 64)));
		Assert.isNull(IconHelper.findMatch([layer], 64, 64));
		Assert.isNull(IconHelper.findNearestMatch([layer], 64, 64));
	}

	private static function icon(path:String, width:Int, height:Null<Int> = null, priority:Int = 0):Icon
	{
		var icon = new Icon(path, width, priority);
		if (height != null) icon.height = height;
		return icon;
	}

	private static function path(icon:Icon):String
	{
		return icon == null ? null : icon.path;
	}
}
