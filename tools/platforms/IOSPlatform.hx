package;

import haxe.Json;
import hxp.ArrayTools;
import hxp.Haxelib;
import hxp.HXML;
import hxp.Log;
import hxp.NDLL;
import hxp.Path;
import hxp.StringTools;
import hxp.System;
#if lime
import lime.graphics.Image;
#end
import lime.tools.Architecture;
import lime.tools.Asset;
import lime.tools.AssetHelper;
import lime.tools.AssetType;
import lime.tools.CPPHelper;
import lime.tools.Dependency;
import lime.tools.DeploymentHelper;
import lime.tools.HXProject;
import lime.tools.Icon;
import lime.tools.IconHelper;
import lime.tools.ImageHelper;
import lime.tools.IOSHelper;
import lime.tools.Keystore;
import lime.tools.LaunchStoryboard;
import lime.tools.NativeSourcesHelper;
import lime.tools.Orientation;
import lime.tools.Platform;
import lime.tools.PlatformTarget;
import lime.tools.ProjectHelper;
import sys.io.File;
import sys.FileSystem;

class IOSPlatform extends PlatformTarget
{
	public function new(command:String, _project:HXProject, targetFlags:Map<String, String>)
	{
		super(command, _project, targetFlags);

		var defaults = new HXProject();

		defaults.meta =
			{
				title: "MyApplication",
				description: "",
				packageName: "com.example.myapp",
				version: "1.0.0",
				company: "",
				companyUrl: "",
				buildNumber: null,
				companyId: ""
			};

		defaults.app =
			{
				main: "Main",
				file: "MyApplication",
				path: "bin",
				preloader: "",
				swfVersion: 17,
				url: "",
				init: null
			};

		defaults.window =
			{
				width: 800,
				height: 600,
				parameters: "{}",
				background: 0xFFFFFF,
				fps: 30,
				hardware: true,
				display: 0,
				resizable: true,
				borderless: false,
				orientation: Orientation.AUTO,
				vsync: false,
				fullscreen: false,
				allowHighDPI: true,
				alwaysOnTop: false,
				antialiasing: 0,
				allowShaders: true,
				requireShaders: false,
				depthBuffer: true,
				stencilBuffer: true,
				colorDepth: 32,
				maximized: false,
				minimized: false,
				hidden: false,
				title: ""
			};

		defaults.architectures = [Architecture.ARM64];
		defaults.window.width = 0;
		defaults.window.height = 0;
		defaults.window.fullscreen = true;
		defaults.window.requireShaders = true;

		for (i in 1...project.windows.length)
		{
			// A copy each, as merge() copies each project window into its own default
			defaults.windows.push(hxp.ObjectTools.copyFields(defaults.window, {}));
		}

		defaults.merge(project);
		project = defaults;

		for (excludeArchitecture in project.excludeArchitectures)
		{
			project.architectures.remove(excludeArchitecture);
		}

		targetDirectory = Path.combine(project.app.path, project.config.getString("ios.output-directory", "ios"));
	}

	public override function build():Void
	{
		if (project.targetFlags.exists("xcode") && System.hostPlatform == MAC)
		{
			System.runCommand("", "open", [targetDirectory + "/" + project.app.file + ".xcodeproj"]);
		}
		else
		{
			IOSHelper.build(project, targetDirectory);

			if (noOutput) return;

			if (!project.targetFlags.exists("simulator"))
			{
				IOSHelper.sign(project, targetDirectory + "/bin");
			}
		}
	}

	public override function deploy():Void
	{
		IOSHelper.deploy(project, targetDirectory);
	}

	public override function display():Void
	{
		if (project.targetFlags.exists("output-file"))
		{
			Sys.println(Path.combine(targetDirectory, project.app.file + ".xcodeproj"));
		}
		else
		{
			Sys.println(getDisplayHXML().toString());
		}
	}

	private function generateContext():Dynamic
	{
		// project = project.clone ();

		project.sources.unshift("");
		project.sources = Path.relocatePaths(project.sources, Path.combine(targetDirectory, project.app.file + "/haxe"));
		// project.dependencies.push ("stdc++");

		if (project.targetFlags.exists("xml"))
		{
			project.haxeflags.push("-xml " + targetDirectory + "/types.xml");
		}

		if (project.targetFlags.exists("json"))
		{
			project.haxeflags.push("--json " + targetDirectory + "/types.json");
		}

		if (project.targetFlags.exists("final"))
		{
			project.haxedefs.set("final", "");
		}

		if (!project.config.exists("ios.identity"))
		{
			project.config.set("ios.identity", "iPhone Developer");
		}

		IOSHelper.getIOSVersion(project);
		project.haxedefs.set("IPHONE_VER", project.environment.get("IPHONE_VER"));

		project.haxedefs.set("HXCPP_CPP11", "1");

		if (project.config.getString("ios.compiler") == "llvm" || project.config.getString("ios.compiler", "clang") == "clang")
		{
			project.haxedefs.set("HXCPP_CLANG", "1");
			project.haxedefs.set("OBJC_ARC", "1");
		}

		var context = project.templateContext;

		context.HAS_ICON = false;
		context.HAS_LAUNCH_IMAGE = false;
		context.OBJC_ARC = false;
		context.KEY_STORE_IDENTITY = project.config.getString("ios.identity");

		if (project.config.exists("ios.provisioning-profile"))
		{
			context.IOS_PROVISIONING_PROFILE = Path.tryFullPath(project.config.getString("ios.provisioning-profile"));
		}

		if (project.config.exists("ios.team-id"))
		{
			context.DEVELOPMENT_TEAM_ID = project.config.getString("ios.team-id");
		}

		context.linkedLibraries = [];

		for (dependency in project.dependencies)
		{
			if (!StringTools.endsWith(dependency.name, ".framework")
				&& !StringTools.endsWith(dependency.name, ".tbd")
				&& !StringTools.endsWith(dependency.path, ".framework")
				&& !StringTools.endsWith(dependency.path, ".xcframework"))
			{
				if (dependency.path != "")
				{
					var name = Path.withoutDirectory(Path.withoutExtension(dependency.path));

					if (dependency.forceLoad)
					{
						project.config.push("ios.linker-flags",
							"-force_load $SRCROOT/$PRODUCT_NAME/lib/$CURRENT_ARCH/" + Path.withoutDirectory(dependency.path));
					}

					if (StringTools.startsWith(name, "lib"))
					{
						name = name.substring(3, name.length);
					}

					context.linkedLibraries.push(name);
				}
				else if (dependency.name != "")
				{
					context.linkedLibraries.push(dependency.name);
				}
			}
		}

		var valid_archs = new Array<String>();
		var armv6 = false;
		var armv7 = false;
		var armv7s = false;
		var arm64 = false;
		var i386 = false;
		var architectures = project.architectures;

		if (architectures == null || architectures.length == 0)
		{
			architectures = [Architecture.ARM64];
		}

		if (project.config.getString("ios.device", "universal") == "universal" || project.config.getString("ios.device") == "iphone")
		{
			if (project.config.getFloat("ios.deployment", 13) < 5)
			{
				ArrayTools.addUnique(architectures, Architecture.ARMV6);
			}
		}

		for (architecture in project.architectures)
		{
			switch (architecture)
			{
				case ARMV6:
					valid_archs.push("armv6");
					armv6 = true;
				case ARMV7:
					valid_archs.push("armv7");
					armv7 = true;
				case ARMV7S:
					valid_archs.push("armv7s");
					armv7s = true;
				case ARM64:
					valid_archs.push("arm64");
					arm64 = true;
				case X86:
					valid_archs.push("i386");
					i386 = true;
				default:
			}
		}

		context.CURRENT_ARCHS = "( " + valid_archs.join(",") + ") ";

		valid_archs.push("x86_64");

		context.VALID_ARCHS = valid_archs.join(" ");
		context.THUMB_SUPPORT = armv6 ? "GCC_THUMB_SUPPORT = NO;" : "";

		var requiredCapabilities:Array<{name:String, value:Bool}> = [];

		if (!armv6 && armv7)
		{
			requiredCapabilities.push({name: "armv7", value: true});
		}
		else if (!armv6 && !armv7 && armv7s)
		{
			requiredCapabilities.push({name: "armv7s", value: true});
		}
		else if (!armv6 && !armv7 && !armv7s && arm64)
		{
			requiredCapabilities.push({name: "arm64", value: true});
		}

		context.REQUIRED_CAPABILITY = requiredCapabilities;
		context.ARMV6 = armv6;
		context.ARMV7 = armv7;
		context.ARMV7S = armv7s;
		context.ARM64 = arm64;
		context.I386 = i386;
		context.TARGET_DEVICES = switch (project.config.getString("ios.device", "universal"))
		{
			case "iphone": "1";
			case "ipad": "2";
			default: "1,2";
		}
		context.DEPLOYMENT = project.config.getString("ios.deployment", "15.0");

		if (project.config.getString("ios.compiler") == "llvm" || project.config.getString("ios.compiler", "clang") == "clang")
		{
			context.OBJC_ARC = true;
		}

		// context.ENABLE_BITCODE = (project.config.getFloat ("ios.deployment", 13) >= 6);
		context.ENABLE_BITCODE = project.config.getBool("ios.enable-bitcode", false);
		context.IOS_COMPILER = project.config.getString("ios.compiler", "clang");
		context.CPP_BUILD_LIBRARY = project.config.getString("cpp.buildLibrary", "hxcpp");

		context.CPP_CACHE_WORKAROUND = "unset HXCPP_COMPILE_CACHE;";

		context.IOS_LINKER_FLAGS = ["-stdlib=libc++"].concat(project.config.getArrayString("ios.linker-flags"));
		context.IOS_NON_EXEMPT_ENCRYPTION = project.config.getBool("ios.non-exempt-encryption", false);

		if (project.config.exists("ios.camera-usage-description"))
		{
			context.IOS_CAMERA_USAGE_DESCRIPTION = StringTools.htmlEscape(project.config.getString("ios.camera-usage-description"), true);
		}

		if (project.config.exists("ios.microphone-usage-description"))
		{
			// Info.plist is XML, so a description with & or < would break it
			context.IOS_MICROPHONE_USAGE_DESCRIPTION = StringTools.htmlEscape(project.config.getString("ios.microphone-usage-description"), true);
		}

		if (project.config.exists("ios.location-usage-description"))
		{
			context.IOS_LOCATION_USAGE_DESCRIPTION = StringTools.htmlEscape(project.config.getString("ios.location-usage-description"), true);
		}

		// ProMotion iPhones run Core Animation above 60 Hz only with this key, which iPads
		// don't need. It is set when a window asks for more than 60 frames a second, so an
		// application at 60 isn't woken at 120 for frames it skips.
		var highFrameRate = false;

		for (window in project.windows)
		{
			if (window.fps != null && window.fps > 60) highFrameRate = true;
		}

		context.IOS_HIGH_FRAME_RATE = project.config.getBool("ios.high-frame-rate", highFrameRate);

		// The privacy manifest gives App Store Connect a reason for each required reason API the application calls
		context.IOS_PRIVACY_ACCESSED_API_TYPES = IOSHelper.privacyAccessedAPITypes(project, "ios");

		switch (project.window.orientation)
		{
			case PORTRAIT:
				context.IOS_APP_ORIENTATION = "<array><string>UIInterfaceOrientationPortrait</string><string>UIInterfaceOrientationPortraitUpsideDown</string></array>";
			case LANDSCAPE:
				context.IOS_APP_ORIENTATION = "<array><string>UIInterfaceOrientationLandscapeLeft</string><string>UIInterfaceOrientationLandscapeRight</string></array>";
			case ALL:
				context.IOS_APP_ORIENTATION = "<array><string>UIInterfaceOrientationLandscapeLeft</string><string>UIInterfaceOrientationLandscapeRight</string><string>UIInterfaceOrientationPortrait</string><string>UIInterfaceOrientationPortraitUpsideDown</string></array>";
			// case "allButUpsideDown":
			// context.IOS_APP_ORIENTATION = "<array><string>UIInterfaceOrientationLandscapeLeft</string><string>UIInterfaceOrientationLandscapeRight</string><string>UIInterfaceOrientationPortrait</string></array>";
			default:
				context.IOS_APP_ORIENTATION = "<array><string>UIInterfaceOrientationLandscapeLeft</string><string>UIInterfaceOrientationLandscapeRight</string><string>UIInterfaceOrientationPortrait</string><string>UIInterfaceOrientationPortraitUpsideDown</string></array>";
		}

		context.ADDL_PBX_BUILD_FILE = "";
		context.ADDL_PBX_FILE_REFERENCE = "";
		context.ADDL_PBX_FRAMEWORKS_BUILD_PHASE = "";
		context.ADDL_PBX_FRAMEWORK_GROUP = "";
		context.ADDL_PBX_COPY_FILES_BUILD_PHASE = "";
		context.ADDL_PBX_BUILD_PHASE_LIST = "";
		context.ADDL_PBX_RUNPATH_SEARCH_PATHS = "";

		context.frameworkSearchPaths = [];

		var dependencies = project.dependencies.copy();
		var embeddedFrameworks = "";

		// libhxcpp's TLS checks certificates with the system's trust store, and leaves
		// Security.framework to the app's link
		if (IOSHelper.linksSecurityFramework(project.config.getString("cpp.buildLibrary", "hxcpp"))
			&& !Lambda.exists(dependencies, function(dependency) return dependency.name == "Security.framework"))
		{
			dependencies.push(new Dependency("Security.framework", null));
		}

		// Lime finds CoreLocation as the application runs, and App Store Connect asks an application that links the
		// calls asking for the location to say why it reads it, so only one that says so links it
		if (project.config.exists("ios.location-usage-description")
			&& !Lambda.exists(dependencies, function(dependency) return dependency.name == "CoreLocation.framework"))
		{
			dependencies.push(new Dependency("CoreLocation.framework", null));
		}

		for (dependency in dependencies)
		{
			var name:String = null;
			var path:String = null;
			var fileType:String = null;
			var local = false;

			if (Path.extension(dependency.name) == "framework")
			{
				name = dependency.name;
				path = "/System/Library/Frameworks/" + dependency.name;
				fileType = "wrapper.framework";
			}
			else if (Path.extension(dependency.name) == "tbd")
			{
				name = dependency.name;
				path = "/usr/lib/" + dependency.name;
				fileType = "sourcecode.text-based-dylib-definition";
			}
			else if (Path.extension(dependency.path) == "framework")
			{
				name = Path.withoutDirectory(dependency.path);
				path = Path.tryFullPath(dependency.path);
				fileType = "wrapper.framework";
				local = true;
			}
			else if (Path.extension(dependency.path) == "xcframework")
			{
				name = Path.withoutDirectory(dependency.path);
				path = Path.tryFullPath(dependency.path);
				fileType = "wrapper.xcframework";
				local = true;
			}

			if (name != null)
			{
				var frameworkID = "11C0000000000018" + StringTools.getUniqueID();
				var fileID = "11C0000000000018" + StringTools.getUniqueID();

				ArrayTools.addUnique(context.frameworkSearchPaths, Path.directory(path));

				context.ADDL_PBX_BUILD_FILE += "		" + frameworkID + " /* " + name + " in Frameworks */ = {isa = PBXBuildFile; fileRef = " + fileID + " /* "
					+ name + " */; };\n";
				context.ADDL_PBX_FILE_REFERENCE += "		" + fileID + " /* " + name + " */ = {isa = PBXFileReference; lastKnownFileType = \"" + fileType
					+ "\"; name = \"" + name + "\"; path = \"" + path + "\"; sourceTree = SDKROOT; };\n";
				context.ADDL_PBX_FRAMEWORKS_BUILD_PHASE += "				" + frameworkID + " /* " + name + " in Frameworks */,\n";
				context.ADDL_PBX_FRAMEWORK_GROUP += "				" + fileID + " /* " + name + " */,\n";

				// A framework of the project's own that asks to be embedded is copied into the app and
				// signed, when it is dynamic. A static one is linked into the app, so it is left out.
				if (dependency.embed && local)
				{
					if (isDynamicFramework(path))
					{
						var embedID = "11C0000000000018" + StringTools.getUniqueID();
						context.ADDL_PBX_BUILD_FILE += "		" + embedID + " /* " + name + " in Embed Frameworks */ = {isa = PBXBuildFile; fileRef = " + fileID
							+ " /* " + name + " */; settings = {ATTRIBUTES = (CodeSignOnCopy, RemoveHeadersOnCopy, ); }; };\n";
						embeddedFrameworks += "				" + embedID + " /* " + name + " in Embed Frameworks */,\n";
					}
					else
					{
						Log.warn(name + " is not a dynamic framework, so it is linked into the application rather than embedded");
					}
				}
			}
		}

		if (embeddedFrameworks != "")
		{
			var phaseID = "11C0000000000018" + StringTools.getUniqueID();
			context.ADDL_PBX_COPY_FILES_BUILD_PHASE = "\n\n/* Begin PBXCopyFilesBuildPhase section */\n		" + phaseID + " /* Embed Frameworks */ = {\n"
				+ "			isa = PBXCopyFilesBuildPhase;\n			buildActionMask = 2147483647;\n			dstPath = \"\";\n			dstSubfolderSpec = 10;\n			files = (\n"
				+ embeddedFrameworks
				+ "			);\n			name = \"Embed Frameworks\";\n			runOnlyForDeploymentPostprocessing = 0;\n		};\n/* End PBXCopyFilesBuildPhase section */";
			context.ADDL_PBX_BUILD_PHASE_LIST = "\n				" + phaseID + " /* Embed Frameworks */,";
			context.ADDL_PBX_RUNPATH_SEARCH_PATHS = "\n				LD_RUNPATH_SEARCH_PATHS = (\n					\"$(inherited)\",\n					\"@executable_path/Frameworks\",\n				);";
		}

		context.HXML_PATH = System.findTemplate(project.templatePaths, "iphone/PROJ/haxe/Build.hxml", false);
		if (context.HXML_PATH == null) context.HXML_PATH = System.findTemplate(project.templatePaths, "ios/template/{{app.file}}/haxe/Build.hxml");
		context.PRERENDERED_ICON = project.config.getBool("ios.prerenderedIcon", false);

		var allowInsecureHTTP = project.config.getString("ios.allow-insecure-http", "*");

		if (allowInsecureHTTP != "*" && allowInsecureHTTP != "true")
		{
			var sites:Array<{domain:String}> = [];

			if (allowInsecureHTTP != "false")
			{
				var domains = project.config.getArrayString("ios.allow-insecure-http");

				for (domain in domains)
				{
					sites.push({domain: domain});
				}
			}

			context.IOS_ALLOW_INSECURE_HTTP = sites;
		}

		var haxelibPath = project.environment.get("HAXELIB_PATH");

		if (haxelibPath != null)
		{
			context.HAXELIB_PATH = 'export HAXELIB_PATH="$haxelibPath";';
		}
		else
		{
			context.HAXELIB_PATH = '';
		}

		return context;
	}

	private override function getDisplayHXML():HXML
	{
		var path = targetDirectory + "/" + project.app.file + "/haxe/Build.hxml";

		// try to use the existing .hxml file. however, if the project file was
		// modified more recently than the .hxml, then the .hxml cannot be
		// considered valid anymore. it may cause errors in editors like vscode.
		if (FileSystem.exists(path)
			&& (project.projectFilePath == null
				|| !FileSystem.exists(project.projectFilePath)
				|| (FileSystem.stat(path).mtime.getTime() > FileSystem.stat(project.projectFilePath).mtime.getTime())))
		{
			return File.getContent(path);
		}
		else
		{
			var context = project.templateContext;
			var hxml = HXML.fromString(context.HAXE_FLAGS);
			hxml.addClassName(context.APP_MAIN);
			hxml.cpp = "_";
			hxml.define("iphone");
			hxml.noOutput = true;
			return hxml;
		}
	}

	public override function rebuild():Void
	{
		CPPHelper.rebuild(project, getRebuildCommands());
	}

	/**
		The native builds `rebuild()` runs, each for one platform and the one architecture that goes with it: an ARM
		one for a device, and x86_64, or arm64 where the hxcpp makes arm64 simulator libraries, for the simulator
		(#2749).
	**/
	public function getRebuildCommands():Array<Array<String>>
	{
		var armv6 = (project.architectures.indexOf(Architecture.ARMV6) > -1 && !project.targetFlags.exists("simulator"));
		var armv7 = (project.architectures.indexOf(Architecture.ARMV7) > -1 && !project.targetFlags.exists("simulator"));
		var armv7s = (project.architectures.indexOf(Architecture.ARMV7S) > -1 && !project.targetFlags.exists("simulator"));
		var arm64 = (command == "rebuild"
			|| (project.architectures.indexOf(Architecture.ARM64) > -1 && !project.targetFlags.exists("simulator")));
		var i386 = (project.architectures.indexOf(Architecture.X86) > -1 && project.targetFlags.exists("simulator"));
		var x86_64 = (command == "rebuild" || project.targetFlags.exists("simulator"));
		// The arm64 simulator is a platform of its own, apart from arm64 devices
		var arm64Simulator = (command == "rebuild" && IOSHelper.buildsArm64Simulator(project.config.getString("cpp.buildLibrary", "hxcpp")))
			|| (project.targetFlags.exists("simulator") && IOSHelper.useArm64Simulator(project));

		var arc = (project.targetFlags.exists("arc"));

		var commands:Array<Array<String>> = [];

		if (armv6) commands.push(["-Dios", "-DHXCPP_CPP11", "-DHXCPP_ARMV6"]);
		if (armv7) commands.push(["-Dios", "-DHXCPP_CPP11", "-DHXCPP_ARMV7"]);
		if (armv7s) commands.push(["-Dios", "-DHXCPP_CPP11", "-DHXCPP_ARMV7S"]);
		if (arm64) commands.push(["-Dios", "-DHXCPP_CPP11", "-DHXCPP_ARM64"]);
		if (i386) commands.push(["-Dios", "-Dsimulator", "-DHXCPP_M32", "-DHXCPP_CPP11"]);
		if (x86_64) commands.push(["-Dios", "-Dsimulator", "-DHXCPP_M64", "-DHXCPP_CPP11"]);
		if (arm64Simulator) commands.push(["-Dios", "-Dsimulator", "-DHXCPP_ARM64", "-DHXCPP_CPP11"]);

		if (arc)
		{
			for (command in commands)
			{
				command.push("-DOBJC_ARC");
			}
		}

		IOSHelper.getIOSVersion(project);
		var iphoneVer = project.environment.get("IPHONE_VER");

		for (command in commands)
		{
			command.push("-DIPHONE_VER=" + iphoneVer);
		}

		return commands;
	}

	public override function run():Void
	{
		if (project.targetFlags.exists("xcode")) return;

		IOSHelper.launch(project, targetDirectory);
	}

	public override function update():Void
	{
		AssetHelper.processLibraries(project, targetDirectory);

		// project = project.clone ();

		// var manifest = new Asset ();
		// manifest.id = "__manifest__";
		// manifest.data = AssetHelper.createManifest (project).serialize ();
		// manifest.resourceName = manifest.flatName = manifest.targetPath = "manifest";
		// manifest.type = AssetType.TEXT;
		// project.assets.push (manifest);

		prepareEmbeddedAssets();

		var context = generateContext();
		context.OUTPUT_DIR = targetDirectory;

		var projectDirectory = targetDirectory + "/" + project.app.file + "/";

		System.mkdir(targetDirectory);
		System.mkdir(projectDirectory);
		System.mkdir(projectDirectory + "/haxe");
		System.mkdir(projectDirectory + "/haxe/lime/installer");

		var iconSizes:Array<IconSize> = [
			{name: "Icon-20.png", size: 20},
			{name: "Icon-Small.png", size: 29},
			{name: "Icon-Small-40.png", size: 40},
			{name: "Icon-20@2x.png", size: 40},
			{name: "Icon-Small-50.png", size: 50},
			{name: "Icon.png", size: 57},
			{name: "Icon-Small@2x.png", size: 58},
			{name: "Icon-20@3x.png", size: 60},
			{name: "Icon-72.png", size: 72},
			{name: "Icon-76.png", size: 76},
			{name: "Icon-Small-40@2x.png", size: 80},
			{name: "Icon-Small@3x.png", size: 87},
			{name: "Icon-Small-50@2x.png", size: 100},
			{name: "Icon@2x.png", size: 114},
			{name: "Icon-60@2x.png", size: 120},
			{name: "Icon-Small-40@3x.png", size: 120},
			{name: "Icon-72@2x.png", size: 144},
			{name: "Icon-76@2x.png", size: 152},
			{name: "Icon-83.5@2x.png", size: 167},
			{name: "Icon-60@3x.png", size: 180}
		];

		context.HAS_ICON = true;

		var iconPath = Path.combine(projectDirectory, "Images.xcassets/AppIcon.appiconset");
		System.mkdir(iconPath);

		var icons = project.icons;

		if (!IconHelper.hasIcons(icons))
		{
			icons = [new Icon(System.findTemplate(project.templatePaths, "default/icon.svg"))];
		}

		for (iconSize in iconSizes)
		{
			if (!IconHelper.createIcon(icons, iconSize.size, iconSize.size, Path.combine(iconPath, iconSize.name)))
			{
				context.HAS_ICON = false;
			}
		}

		// App Store Connect turns down an App Store icon with an alpha channel, so it is drawn over white
		if (!IconHelper.createOpaqueIcon(icons, 1024, 1024, Path.combine(iconPath, "Icon-Marketing.png"), 0xFFFFFF))
		{
			context.HAS_ICON = false;
		}

		if (project.launchStoryboard != null)
		{
			var sb = project.launchStoryboard;

			var assetsPath = sb.assetsPath;
			var imagesets:Array<ImageSet> = [];

			for (asset in sb.assets)
			{
				switch (asset.type)
				{
					case "imageset":
						var imageset = cast(asset, ImageSet);
						imagesets.push(imageset);

						var imagesetPath = Path.combine(projectDirectory, "Images.xcassets/" + imageset.name + ".imageset");
						System.mkdir(imagesetPath);

						var baseImageName = Path.withoutExtension(imageset.name);

						var imageScales = ["1x", "2x", "3x"];
						var images:Array<{idiom:String, filename:String, scale:String}> = [];
						for (scale in imageScales)
						{
							var filename = baseImageName + (scale == "1x" ? "" : "@" + scale) + ".png";
							if (FileSystem.exists(Path.combine(assetsPath, filename)))
							{
								images.push({idiom: "universal", filename: filename, scale: scale});
								System.copyFile(Path.combine(assetsPath, filename), Path.combine(imagesetPath, filename));

								if (imageset.width == 0 || imageset.height == 0)
								{
									var dim = ImageHelper.readPNGImageSize(Path.combine(assetsPath, filename));
									var scaleValue = Std.parseInt(scale.charAt(0));
									imageset.width = Std.int(dim.width / scaleValue);
									imageset.height = Std.int(dim.height / scaleValue);
								}
							}
						}

						var contents =
							{
								images: images,
								info:
									{
										version: "1",
										author: "xcode"
									}
							};

						File.saveContent(Path.combine(imagesetPath, "Contents.json"), Json.stringify(contents));

					default:
				}
			}

			if (sb.template != null)
			{
				sb.templateContext.imagesets = [];

				for (imageset in imagesets)
				{
					sb.templateContext.imagesets.push(
						{
							name: imageset.name,
							width: imageset.width,
							height: imageset.height,
						});
				}

				var deployment:String = context.DEPLOYMENT;
				var parts = deployment.split(".");
				var major = Std.parseInt(parts[0]);
				var minor = parts.length >= 2 ? Std.parseInt(parts[1]) : 0;
				var patch = parts.length >= 3 ? Std.parseInt(parts[2]) : 0;

				Reflect.setField(sb.templateContext, "deploymentVersion",
					{
						major: major,
						minor: minor,
						patch: patch,
						code: Std.parseInt("0x" + major + minor + patch)
					});

				System.copyFileTemplate(project.templatePaths, "ios/storyboards/" + sb.template, projectDirectory + sb.template, sb.templateContext, true,
					true);
				context.IOS_LAUNCH_STORYBOARD = Path.withoutExtension(sb.template);
			}
			else
			{
				System.copyFile(sb.path, projectDirectory + Path.withoutDirectory(sb.path));
				context.IOS_LAUNCH_STORYBOARD = Path.withoutDirectory(Path.withoutExtension(sb.path));
			}
		}
		else
		{
			var splashSizes:Array<SplashSize> = [
				{name: "Default.png", w: 320, h: 480}, // iPhone, portrait
				{name: "Default@2x.png", w: 640, h: 960}, // iPhone Retina, portrait
				{name: "Default-568h@2x.png", w: 640, h: 1136}, // iPhone 5, portrait
				{name: "Default-667h@2x.png", w: 750, h: 1334}, // iPhone 6, portrait
				{name: "Default-736h@3x.png", w: 1242, h: 2208}, // iPhone 6 Plus, portrait
				{name: "Default-Landscape.png", w: 1024, h: 768}, // iPad, landscape
				{name: "Default-Landscape@2x.png", w: 2048, h: 1536}, // iPad Retina, landscape
				{name: "Default-736h-Landscape@3x.png", w: 2208, h: 1242}, // iPhone 6 Plus, landscape
				{name: "Default-Portrait.png", w: 768, h: 1024}, // iPad, portrait
				{name: "Default-Portrait@2x.png", w: 1536, h: 2048}, // iPad Retina, portrait
				{name: "Default-812h@3x.png", w: 1125, h: 2436}, // iPhone X, portrait
				{name: "Default-Landscape-812h@3x.png", w: 2436, h: 1125} // iPhone X, landscape
			];

			var splashScreenPath = Path.combine(projectDirectory, "Images.xcassets/LaunchImage.launchimage");
			System.mkdir(splashScreenPath);

			for (size in splashSizes)
			{
				var match = false;

				for (splashScreen in project.splashScreens)
				{
					if (splashScreen.width == size.w && splashScreen.height == size.h && Path.extension(splashScreen.path) == "png")
					{
						System.copyFile(splashScreen.path, Path.combine(splashScreenPath, size.name));
						match = true;
					}
				}

				if (!match)
				{
					var imagePath = Path.combine(splashScreenPath, size.name);

					if (!FileSystem.exists(imagePath))
					{
						#if (lime && lime_cffi && !macro)
						Log.info("", " - \x1b[1mGenerating image:\x1b[0m " + imagePath);

						var background = project.window.background != null ? project.window.background & 0xFFFFFF : 0x000000;
						var image = new Image(null, 0, 0, size.w, size.h, (0xFF << 24) | background);
						var bytes = image.encode(PNG);

						File.saveBytes(imagePath, bytes);
						#end
					}
				}
			}

			context.HAS_LAUNCH_IMAGE = true;
		}

		System.mkdir(projectDirectory + "/resources");
		System.mkdir(projectDirectory + "/haxe/build");

		// Long deprecated template path

		ProjectHelper.recursiveSmartCopyTemplate(project, "iphone/resources", projectDirectory + "/resources", context, true, false);

		// New template path

		ProjectHelper.recursiveSmartCopyTemplate(project, "ios/template", targetDirectory, context);

		// Recently deprecated template paths

		ProjectHelper.recursiveSmartCopyTemplate(project, "iphone/PROJ/haxe", projectDirectory + "/haxe", context, true, false);
		ProjectHelper.recursiveSmartCopyTemplate(project, "haxe", projectDirectory + "/haxe", context, true, false);
		ProjectHelper.recursiveSmartCopyTemplate(project, "iphone/PROJ/Classes", projectDirectory + "/Classes", context, true, false);
		ProjectHelper.recursiveSmartCopyTemplate(project, "iphone/PROJ/Images.xcassets", projectDirectory + "/Images.xcassets", context, true, false);
		System.copyFileTemplate(project.templatePaths, "iphone/PROJ/PROJ-Info.plist", projectDirectory + "/" + project.app.file + "-Info.plist", context,
			true, false);
		System.copyFileTemplate(project.templatePaths, "iphone/PROJ/PROJ-Prefix.pch", projectDirectory + "/" + project.app.file + "-Prefix.pch", context,
			true, false);
		ProjectHelper.recursiveSmartCopyTemplate(project, "iphone/PROJ.xcodeproj", targetDirectory + "/" + project.app.file + ".xcodeproj", context, true,
			false);

		// Merge plist files
		var plistFiles = System.readDirectory(projectDirectory).filter(function(fileName:String)
		{
			return fileName.substr(-11) == "-Info.plist" && fileName != projectDirectory + "/" + project.app.file + "-Info.plist";
		});
		for (plist in plistFiles)
		{
			System.runCommand(project.workingDirectory, "/usr/libexec/PlistBuddy", [
				"-x",
				"-c",
				"Merge '" + plist + "'",
				projectDirectory + "/" + project.app.file + "-Info.plist"
			]);
		}

		System.mkdir(projectDirectory + "/lib");

		for (archID in 0...7)
		{
			var arch = ["armv6", "armv7", "armv7s", "arm64", "i386", "x86_64", "arm64-simulator"][archID];

			if (arch == "armv6" && !context.ARMV6) continue;

			if (arch == "armv7" && !context.ARMV7) continue;

			if (arch == "armv7s" && !context.ARMV7S) continue;

			if (arch == "arm64" && !context.ARM64) continue;

			if (arch == "i386" && !context.I386) continue;

			// Only where the simulator build is for arm64, as there is no other library to fall back to
			if (arch == "arm64-simulator" && !(project.targetFlags.exists("simulator") && IOSHelper.useArm64Simulator(project))) continue;

			var libExt = [
				".iphoneos.a",
				".iphoneos-v7.a",
				".iphoneos-v7s.a",
				".iphoneos-64.a",
				".iphonesim.a",
				".iphonesim-64.a",
				".iphonesim-arm64.a"
			][archID];

			System.mkdir(projectDirectory + "/lib/" + arch);
			System.mkdir(projectDirectory + "/lib/" + arch + "-debug");

			for (ndll in project.ndlls)
			{
				// if (ndll.haxelib != null) {

				var releaseLib = NDLL.getLibraryPath(ndll, "iPhone", "lib", libExt);
				var debugLib = NDLL.getLibraryPath(ndll, "iPhone", "lib", libExt, true);
				var releaseDest = projectDirectory + "/lib/" + arch + "/lib" + ndll.name + ".a";
				var debugDest = projectDirectory + "/lib/" + arch + "-debug/lib" + ndll.name + ".a";

				if (!FileSystem.exists(releaseLib))
				{
					releaseLib = NDLL.getLibraryPath(ndll, "iPhone", "lib", ".iphoneos.a");
					debugLib = NDLL.getLibraryPath(ndll, "iPhone", "lib", ".iphoneos.a", true);
				}

				NativeSourcesHelper.checkLibrary(releaseLib);
				System.copyIfNewer(releaseLib, releaseDest);

				if (FileSystem.exists(debugLib) && debugLib != releaseLib)
				{
					NativeSourcesHelper.checkLibrary(debugLib);
					System.copyIfNewer(debugLib, debugDest);
				}
				else if (FileSystem.exists(debugDest))
				{
					FileSystem.deleteFile(debugDest);
				}

				// }
			}

			for (dependency in project.dependencies)
			{
				if (StringTools.endsWith(dependency.path, ".a"))
				{
					var fileName = Path.withoutDirectory(dependency.path);

					if (!StringTools.startsWith(fileName, "lib"))
					{
						fileName = "lib" + fileName;
					}

					copyIfNewer(dependency.path, projectDirectory + "/lib/" + arch + "/" + fileName);
				}
			}
		}

		// The Xcode project names the assets folder among its resources, and Xcode 27 fails a build
		// whose folder isn't there, which it isn't with no assets to copy
		System.mkdir(Path.combine(projectDirectory, "assets"));
		copyProjectAssets(projectDirectory, "assets", context);

		if (project.targetFlags.exists("xcode") && System.hostPlatform == MAC && command == "update")
		{
			System.runCommand("", "open", [targetDirectory + "/" + project.app.file + ".xcodeproj"]);
		}
	}

	/*private function updateLaunchImage () {

		var destination = buildDirectory + "/ios";
		System.mkdir (destination);

		var has_launch_image = false;
		if (launchImages.length > 0) has_launch_image = true;

		for (launchImage in launchImages) {

			var splitPath = launchImage.name.split ("/");
			var path = destination + "/" + splitPath[splitPath.length - 1];
			System.copyFile (launchImage.name, path, context, false);

		}

		context.HAS_LAUNCH_IMAGE = has_launch_image;

	}*/
	@ignore public override function install():Void {}

	@ignore public override function trace():Void {}

	@ignore public override function uninstall():Void {}

	/**
		Whether a framework's binary is a dynamic library, which the app has to carry, rather than a
		static library, which is linked into it. A universal binary is read through its first
		architecture, and an .xcframework through its first framework.
	**/
	private static function isDynamicFramework(path:String):Bool
	{
		if (Path.extension(path) == "xcframework")
		{
			if (!FileSystem.exists(path) || !FileSystem.isDirectory(path)) return false;

			for (slice in FileSystem.readDirectory(path))
			{
				var slicePath = Path.combine(path, slice);
				if (!FileSystem.isDirectory(slicePath)) continue;

				for (item in FileSystem.readDirectory(slicePath))
				{
					if (Path.extension(item) == "framework")
					{
						return isDynamicFramework(Path.combine(slicePath, item));
					}
				}
			}

			return false;
		}

		var binary = Path.combine(path, Path.withoutExtension(Path.withoutDirectory(path)));
		if (!FileSystem.exists(binary) || FileSystem.isDirectory(binary)) return false;

		var input = File.read(binary, true);

		try
		{
			var header = input.read(8);
			var offset = 0;

			// A universal binary's header is big-endian, and the first architecture's offset follows
			// its CPU type and subtype, in 32 bits, or 64 bits in a 64-bit header
			if (header.get(0) == 0xCA && header.get(1) == 0xFE && header.get(2) == 0xBA && (header.get(3) == 0xBE || header.get(3) == 0xBF))
			{
				input.bigEndian = true;
				input.read(8);
				// A 64-bit offset's high half, which no framework comes near
				if (header.get(3) == 0xBF) input.readInt32();
				offset = input.readInt32();
				input.seek(offset, sys.io.FileSeek.SeekBegin);
				header = input.read(8);
			}

			// A static library is an ar archive. A Mach-O header gives its file type after the CPU
			// type and subtype, in the header's own byte order, where 6 is a dynamic library.
			var isDylib = false;

			if (header.get(0) == 0xCF || header.get(0) == 0xCE)
			{
				input.bigEndian = false;
				input.seek(offset + 12, sys.io.FileSeek.SeekBegin);
				isDylib = header.get(1) == 0xFA && header.get(2) == 0xED && header.get(3) == 0xFE && input.readInt32() == 6;
			}
			else if (header.get(0) == 0xFE && header.get(1) == 0xED && header.get(2) == 0xFA)
			{
				input.bigEndian = true;
				input.seek(offset + 12, sys.io.FileSeek.SeekBegin);
				isDylib = input.readInt32() == 6;
			}

			input.close();
			return isDylib;
		}
		catch (e:Dynamic)
		{
			input.close();
			return false;
		}
	}
}

private typedef IconSize =
{
	name:String,
	size:Int,
}

private typedef SplashSize =
{
	name:String,
	w:Int,
	h:Int,
}
