import lime.tools.ConfigHelper;
import sys.FileSystem;
import sys.io.File;
import utest.Assert;
import utest.Test;

/**
	The Lime config, ~/.lime/config.xml or the file `LIME_CONFIG` names, which `lime config` and `lime setup`
	write: "lime config NAME VALUE" sets a value, "lime config NAME" prints it and "lime config remove NAME"
	removes it. Every command reads the file, so it has to stay a project file that can be read.
**/
class ConfigHelperTest extends Test
{
	private var configPath:String;
	private var fixture:Fixture;

	public function new()
	{
		super();
	}

	public function setup():Void
	{
		fixture = new Fixture();
		configPath = @:privateAccess ConfigHelper.configPath;
		@:privateAccess ConfigHelper.configPath = fixture.directory + "/config.xml";
		ConfigHelper.writeConfig(ConfigHelper.getConfigPath(), ["FIRST" => "one", "SECOND" => "two"]);
		fixture.prepare();
	}

	public function teardown():Void
	{
		@:privateAccess ConfigHelper.configPath = configPath;
		fixture.dispose();
	}

	public function testANewConfigHoldsTheValuesItIsGiven():Void
	{
		Assert.equals("one", ConfigHelper.getConfigValue("FIRST"));
		Assert.equals("two", ConfigHelper.getConfigValue("SECOND"));
		Assert.isNull(ConfigHelper.getConfigValue("THIRD"));
	}

	public function testAValueIsAdded():Void
	{
		ConfigHelper.writeConfigValue("THIRD", "three");

		Assert.equals("one", ConfigHelper.getConfigValue("FIRST"));
		Assert.equals("two", ConfigHelper.getConfigValue("SECOND"));
		Assert.equals("three", ConfigHelper.getConfigValue("THIRD"));
	}

	public function testAValueIsReplaced():Void
	{
		ConfigHelper.writeConfigValue("THIRD", "three");
		ConfigHelper.writeConfigValue("FIRST", "1");
		ConfigHelper.writeConfigValue("THIRD", "3");

		Assert.equals("1", ConfigHelper.getConfigValue("FIRST"));
		Assert.equals("two", ConfigHelper.getConfigValue("SECOND"));
		Assert.equals("3", ConfigHelper.getConfigValue("THIRD"));
		Assert.equals(2, File.getContent(ConfigHelper.getConfigPath()).split("THIRD").length, "THIRD is written twice");
	}

	public function testAValueIsRemoved():Void
	{
		ConfigHelper.writeConfigValue("THIRD", "three");
		ConfigHelper.removeConfigValue("FIRST");
		ConfigHelper.removeConfigValue("THIRD");
		ConfigHelper.removeConfigValue("FOURTH");

		Assert.isNull(ConfigHelper.getConfigValue("FIRST"));
		Assert.equals("two", ConfigHelper.getConfigValue("SECOND"));
		Assert.isNull(ConfigHelper.getConfigValue("THIRD"));
	}

	// A folder can have an "&" in its name, as in C:\R&D\sdk, which XML has to escape
	public function testAValueCanHoldCharactersXmlEscapes():Void
	{
		for (value in ["C:/R&D/sdk", "a < b > c", "it's", "say \"hello\"", "&amp;"])
		{
			ConfigHelper.writeConfigValue("ANDROID_SDK", value);
			assertReadable(value);
			Assert.equals(value, ConfigHelper.getConfigValue("ANDROID_SDK"));

			// And in place of the value it now has
			ConfigHelper.writeConfigValue("ANDROID_SDK", value);
			assertReadable(value);
			Assert.equals(value, ConfigHelper.getConfigValue("ANDROID_SDK"));
			ConfigHelper.removeConfigValue("ANDROID_SDK");
		}

		var path = fixture.directory + "/new.xml";
		@:privateAccess ConfigHelper.configPath = path;
		ConfigHelper.writeConfig(path, ["ANDROID_SDK" => "C:/R&D/sdk"]);
		assertReadable("C:/R&D/sdk in a new config");
		Assert.equals("C:/R&D/sdk", ConfigHelper.getConfigValue("ANDROID_SDK"));
	}

	public function testAConfigThatIsNotThereIsNone():Void
	{
		@:privateAccess ConfigHelper.configPath = fixture.directory + "/missing.xml";

		Assert.isNull(ConfigHelper.getConfig());
		Assert.isFalse(FileSystem.exists(fixture.directory + "/missing.xml"));
	}

	// "LIME_CONFIG" names the file to use in place of the one in the home folder
	public function testTheEnvironmentCanNameTheConfig():Void
	{
		var previous = Sys.getEnv("LIME_CONFIG");
		var path = fixture.write("other.xml", '<config><define name="FIRST" value="other" /></config>');

		@:privateAccess ConfigHelper.configPath = null;
		Sys.putEnv("LIME_CONFIG", path);

		var found = ConfigHelper.getConfigPath();
		var value = ConfigHelper.getConfigValue("FIRST");
		Environment.restore("LIME_CONFIG", previous);

		Assert.equals(path, found);
		Assert.equals("other", value);
	}

	// The tools end on a config that isn't XML, so it is read here first
	private function assertReadable(value:String, ?pos:haxe.PosInfos):Void
	{
		try
		{
			PlatformFixture.xml(File.getContent(ConfigHelper.getConfigPath()));
			Assert.pass(pos);
		}
		catch (e:Dynamic)
		{
			Assert.fail("the config can't be read with the value " + value + ": " + e, pos);
			ConfigHelper.writeConfig(ConfigHelper.getConfigPath(), new Map());
			FileSystem.deleteFile(ConfigHelper.getConfigPath());
			ConfigHelper.writeConfig(ConfigHelper.getConfigPath(), new Map());
		}
	}
}
