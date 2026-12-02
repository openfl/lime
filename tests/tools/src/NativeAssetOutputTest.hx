import lime.tools.Platform;
import utest.Assert;
import utest.Test;

/**
	Where `lime update` leaves a desktop application's assets. CHANGELOG 8.4.0: "Changed embedded
	assets to no longer be copied to the output folder", as they are in the executable, and "Changed
	asset copying and embedding to behave consistently across targets". An asset that isn't embedded
	is copied beside the application (on macOS, into the bundle's resources), and one that is
	embedded is not, on Windows, Linux and macOS alike.
**/
class NativeAssetOutputTest extends Test
{
	private static var PROJECT = '<project>
			<app main="Main" file="MyApplication" path="Export" />
			<assets path="assets/embedded.txt" embed="true" />
			<assets path="assets/loaded.txt" embed="false" />
			<assets path="assets/default.txt" />
		</project>';

	private var fixture:Fixture;
	private var output:PlatformFixture;

	public function new()
	{
		super();
	}

	public function setup():Void
	{
		fixture = new Fixture();
		fixture.write("Main.hx", "class Main {}");

		for (name in ["embedded", "loaded", "default"])
		{
			fixture.write("assets/" + name + ".txt", name);
		}

		output = new PlatformFixture(fixture);
	}

	public function teardown():Void
	{
		fixture.dispose();
	}

	public function testOnWindowsAnEmbeddedAssetIsNotCopiedBesideTheApplication():Void
	{
		// C++ on every host, as Neko builds made on another host are not Windows applications
		fixture.targetFlags.set("cpp", "");
		assertOutput(WINDOWS, "bin/");
	}

	public function testOnLinuxAnEmbeddedAssetIsNotCopiedBesideTheApplication():Void
	{
		assertOutput(LINUX, "bin/");
	}

	public function testOnMacAnEmbeddedAssetIsNotCopiedIntoTheResources():Void
	{
		assertOutput(MAC, "bin/MyApplication.app/Contents/Resources/");
	}

	// An asset copied by an earlier update, then marked to embed, is not left in the output folder
	public function testAnAssetEmbeddedSinceTheLastUpdateLeavesTheOutputFolder():Void
	{
		for (target in [WINDOWS, LINUX, MAC])
		{
			fixture.target = target;
			fixture.targetFlags = (target == WINDOWS ? ["cpp" => ""] : new Map());
			var folder = folderFor(target);

			output.update(StringTools.replace(PROJECT, 'path="assets/embedded.txt" embed="true"', 'path="assets/embedded.txt"'));
			Assert.equals("embedded", readOrNull(folder + "assets/embedded.txt"), Std.string(target) + ": the asset was not copied while it was not embedded");

			output.update(PROJECT);
			Assert.isFalse(output.exists(folder + "assets/embedded.txt"), Std.string(target) + ": the asset embedded since the last update is still in " + folder);
			Assert.equals("loaded", readOrNull(folder + "assets/loaded.txt"), Std.string(target));
		}
	}

	private function assertOutput(target:Platform, folder:String, ?pos:haxe.PosInfos):Void
	{
		fixture.target = target;
		output.update(PROJECT);

		Assert.isFalse(output.exists(folder + "assets/embedded.txt"), "the embedded asset was copied to " + folder, pos);
		Assert.equals("loaded", readOrNull(folder + "assets/loaded.txt"), "the asset marked embed=\"false\"", pos);
		Assert.equals("default", readOrNull(folder + "assets/default.txt"), "the asset without embed", pos);
	}

	private static function folderFor(target:Platform):String
	{
		return target == MAC ? "bin/MyApplication.app/Contents/Resources/" : "bin/";
	}

	private function readOrNull(file:String):String
	{
		return output.exists(file) ? output.read(file) : null;
	}
}
