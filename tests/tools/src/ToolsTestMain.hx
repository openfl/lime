import utest.Runner;
import utest.ui.Report;

class ToolsTestMain
{
	public static function main():Void
	{
		// ZestTargetTest gives the tools this program in place of the zest command
		if (ZestCommand.isThisProgram())
		{
			ZestCommand.main();
			return;
		}

		// LaunchArgumentsTest starts this program as the command-line tools, which read their own
		// command line, so what reaches the application from it can be tested
		if (Sys.getEnv(LaunchArgumentsTest.RUN_TOOLS) == "1")
		{
			CommandLineTools.main();
			return;
		}

		// And in the place of a program the tools run, to write down what it was given
		if (StandIn.isAsked())
		{
			StandIn.run();
			return;
		}

		var runner = new Runner();
		runner.addCase(new DesktopSourceTest());
		runner.addCase(new ConditionalsTest());
		runner.addCase(new MetaAndAppTest());
		runner.addCase(new WindowTest());
		runner.addCase(new IncludeTest());
		runner.addCase(new HaxelibTest());
		runner.addCase(new OpenFLWindowScaleTest());
		runner.addCase(new HaxeArgumentsTest());
		runner.addCase(new AssetsTest());
		runner.addCase(new AssetEmbeddingTest());
		runner.addCase(new AssetLibrariesTest());
		runner.addCase(new AssetBundleTest());
		runner.addCase(new NativeAssetOutputTest());
		runner.addCase(new PackedLibraryTest());
		runner.addCase(new CreateTemplateTest());
		runner.addCase(new EmbeddedLibraryTest());
		runner.addCase(new ConfigTest());
		runner.addCase(new ConfigHelperTest());
		runner.addCase(new ProjectElementsTest());
		runner.addCase(new ConfigDataTest());
		runner.addCase(new HXProjectTest());
		runner.addCase(new PlatformTargetTest());
		runner.addCase(new ProjectHelperTest());
		runner.addCase(new TemplateContextTest());
		runner.addCase(new HTML5OutputTest());
		runner.addCase(new ElectronOutputTest());
		runner.addCase(new AndroidOutputTest());
		runner.addCase(new LimeNineWarningTest());
		runner.addCase(new AndroidIconTest());
		runner.addCase(new IOSOutputTest());
		runner.addCase(new TVOSOutputTest());
		runner.addCase(new AppleRebuildTest());
		runner.addCase(new XCodeHelperTest());
		runner.addCase(new WindowsOutputTest());
		runner.addCase(new WindowsCrossBuildTest());
		runner.addCase(new ZestTargetTest());
		runner.addCase(new NativeFilesTest());
		runner.addCase(new TemplateAssetOutputTest());
		runner.addCase(new HashlinkHelperTest());
		runner.addCase(new AppleOutputTest());
		runner.addCase(new OpenURLTest());
		runner.addCase(new NativeSourcesTest());
		runner.addCase(new BuildEnvironmentTest());
		runner.addCase(new DiagnoseTest());
		runner.addCase(new CPPHelperTest());
		runner.addCase(new HxcppCommandTest());
		runner.addCase(new HTML5MinifyTest());
		runner.addCase(new IconHelperTest());
		runner.addCase(new ModuleHelperTest());
		runner.addCase(new LaunchArgumentsTest());
		runner.addCase(new CommandLineTest());
		runner.addCase(new WebServerTest());
		runner.addCase(new SourceWatcherTest());
		runner.addCase(new UnitTestSourcesTest());
		runner.addCase(new ScriptableSourceTest());
		runner.addCase(new HaxeThreeSourceTest());
		runner.addCase(new NodeJSSourceTest());
		runner.addCase(new WorkflowTest());
		runner.addCase(new AndroidSourceTest());
		runner.addCase(new ChangelogTest());
		runner.addCase(new NativePrimitivesTest());
		runner.addCase(new NativeBuildFlagsTest());
		runner.addCase(new VulkanSourceTest());

		// Each test is named as it starts, so a run that stops (the tools exit on errors) shows where
		runner.onTestStart.add(function(handler)
		{
			Sys.println("Running " + Type.getClassName(Type.getClass(handler.fixture.target)) + "." + handler.fixture.method);
			Sys.stdout().flush();
		});

		Report.create(runner);
		runner.run();
	}
}
