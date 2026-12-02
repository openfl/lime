package;

import hxp.ArrayTools;
import hxp.Haxelib;
import hxp.HXML;
import hxp.Log;
import hxp.Path;
import hxp.System;
import lime.tools.AndroidHelper;
import lime.tools.Architecture;
import lime.tools.AssetHelper;
import lime.tools.AssetType;
import lime.tools.CPPHelper;
import lime.tools.DeploymentHelper;
import lime.tools.HXProject;
import lime.tools.Icon;
import lime.tools.IconHelper;
import lime.tools.Orientation;
import lime.tools.PlatformTarget;
import lime.tools.ProjectHelper;
import sys.io.File;
import sys.FileSystem;

class AndroidPlatform extends PlatformTarget
{
	private var deviceID:String;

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

		if (project.targetFlags.exists("simulator") || project.targetFlags.exists("emulator"))
		{
			defaults.architectures = [Architecture.X64, Architecture.ARM64];
		}
		else
		{
			defaults.architectures = [Architecture.ARMV7, Architecture.ARM64];
		}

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

		if (command != "display" && command != "clean")
		{
			// project = project.clone ();

			if (!project.environment.exists("ANDROID_SETUP"))
			{
				Log.error("You need to run \"lime setup android\" before you can use the Android target");
			}

			if (ArrayTools.containsValue(project.architectures, Architecture.ARMV5)
				|| ArrayTools.containsValue(project.architectures, Architecture.ARMV6))
			{
				Log.warn("The armv5 and armv6 architectures (armeabi) are deprecated on Android, and Lime 9 removes them. The Android NDK dropped armeabi in r17, so build armv7 or arm64 instead.");
			}

			AndroidHelper.initialize(project);

			if (deviceID == null && project.targetFlags.exists("device"))
			{
				deviceID = project.targetFlags.get("device") + ":5555";
			}
		}

		targetDirectory = Path.combine(project.app.path, project.config.getString("android.output-directory", "android"));
	}

	public override function build():Void
	{
		var destination = targetDirectory + "/bin";
		var hxml = targetDirectory + "/haxe/" + buildType + ".hxml";
		var sourceSet = destination + "/app/src/main";

		var hasARMV5 = (ArrayTools.containsValue(project.architectures, Architecture.ARMV5)
			|| ArrayTools.containsValue(project.architectures, Architecture.ARMV6));
		var hasARMV7 = ArrayTools.containsValue(project.architectures, Architecture.ARMV7);
		var hasARM64 = ArrayTools.containsValue(project.architectures, Architecture.ARM64);
		var hasX86 = ArrayTools.containsValue(project.architectures, Architecture.X86);
		var hasX64 = ArrayTools.containsValue(project.architectures, Architecture.X64);

		var architectures:Array<Architecture> = [];

		if (hasARMV5) architectures.push(Architecture.ARMV5);
		if (hasARMV7) architectures.push(Architecture.ARMV7);
		if (hasARM64) architectures.push(Architecture.ARM64);
		if (hasX86) architectures.push(Architecture.X86);
		if (hasX64) architectures.push(Architecture.X64);

		if (architectures.length == 0)
		{
			Log.warn("No architecture selected, defaulting to ARM64.");

			hasARM64 = true;

			architectures.push(Architecture.ARM64);
		}

		for (architecture in architectures)
		{
			var minSDKVer = project.config.getInt("android.minimum-sdk-version", 21);
			// PLATFORM define needed for older ndk and gcc toolchain
			var haxeParams = [
				hxml,
				"-D",
				"android",
				"-D",
				'PLATFORM_NUMBER=$minSDKVer',
				"-D",
				'PLATFORM=android-$minSDKVer'
			];
			var cppParams = ["-Dandroid", '-DPLATFORM_NUMBER=$minSDKVer', '-DPLATFORM=android-$minSDKVer'];
			var path = sourceSet + "/jniLibs/armeabi";
			var suffix = ".so";

			if (architecture == Architecture.ARMV7)
			{
				haxeParams.push("-D");
				haxeParams.push("HXCPP_ARMV7");
				cppParams.push("-DHXCPP_ARMV7");
				path = sourceSet + "/jniLibs/armeabi-v7a";
				suffix = "-v7.so";
			}
			else if (architecture == Architecture.ARM64)
			{
				haxeParams.push("-D");
				haxeParams.push("HXCPP_ARM64");
				cppParams.push("-DHXCPP_ARM64");
				path = sourceSet + "/jniLibs/arm64-v8a";
				suffix = "-64.so";
			}
			else if (architecture == Architecture.X86)
			{
				haxeParams.push("-D");
				haxeParams.push("HXCPP_X86");
				cppParams.push("-DHXCPP_X86");
				path = sourceSet + "/jniLibs/x86";
				suffix = "-x86.so";
			}
			else if (architecture == Architecture.X64)
			{
				haxeParams.push("-D");
				haxeParams.push("HXCPP_X86_64");
				cppParams.push("-DHXCPP_X86_64");
				path = sourceSet + "/jniLibs/x86_64";
				suffix = "-x86_64.so";
			}

			for (ndll in project.ndlls)
			{
				ProjectHelper.copyLibrary(project, ndll, "Android", "lib", suffix, path, project.debug, ".so");
			}

			System.runCommand("", "haxe", haxeParams);

			if (noOutput) continue;

			CPPHelper.compile(project, targetDirectory + "/obj", cppParams);

			System.copyIfNewer(targetDirectory + "/obj/libApplicationMain" + (project.debug ? "-debug" : "") + suffix, path + "/libApplicationMain.so");
		}

		if (!hasARMV5)
		{
			if (FileSystem.exists(sourceSet + "/jniLibs/armeabi"))
			{
				System.removeDirectory(sourceSet + "/jniLibs/armeabi");
			}
		}

		if (!hasARMV7)
		{
			if (FileSystem.exists(sourceSet + "/jniLibs/armeabi-v7a"))
			{
				System.removeDirectory(sourceSet + "/jniLibs/armeabi-v7a");
			}
		}

		if (!hasARM64)
		{
			if (FileSystem.exists(sourceSet + "/jniLibs/arm64-v8a"))
			{
				System.removeDirectory(sourceSet + "/jniLibs/arm64-v8a");
			}
		}

		if (!hasX86)
		{
			if (FileSystem.exists(sourceSet + "/jniLibs/x86"))
			{
				System.removeDirectory(sourceSet + "/jniLibs/x86");
			}
		}

		if (!hasX64)
		{
			if (FileSystem.exists(sourceSet + "/jniLibs/x86_64"))
			{
				System.removeDirectory(sourceSet + "/jniLibs/x86_64");
			}
		}

		if (noOutput) return;

		AndroidHelper.build(project, destination);
	}

	public override function deploy():Void
	{
		DeploymentHelper.deploy(project, targetFlags, targetDirectory, "Android");
	}

	public override function display():Void
	{
		if (project.targetFlags.exists("output-file"))
		{
			var build = "-debug";
			if (project.keystore != null)
			{
				build = "-release";
			}

			var outputDirectory:String = null;
			if (project.config.exists("android.gradle-build-directory"))
			{
				outputDirectory = Path.combine(project.config.getString("android.gradle-build-directory"), project.app.file + "/app/outputs/apk");
			}
			else
			{
				outputDirectory = Path.combine(FileSystem.fullPath(targetDirectory), "bin/app/build/outputs/apk");
			}

			Sys.println(Path.combine(outputDirectory, project.app.file + build + ".apk"));
		}
		else
		{
			Sys.println(getDisplayHXML().toString());
		}
	}

	private override function getDisplayHXML():HXML
	{
		var path = targetDirectory + "/haxe/" + buildType + ".hxml";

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
			hxml.noOutput = true;
			return hxml;
		}
	}

	public override function install():Void
	{
		var build = "debug";

		if (project.keystore != null)
		{
			build = "release";
		}

		if (project.environment.exists("ANDROID_GRADLE_TASK"))
		{
			var task = project.environment.get("ANDROID_GRADLE_TASK");
			if (task == "assembleDebug")
			{
				build = "debug";
			}
			else
			{
				build = "release";
			}
		}

		var outputDirectory:String = null;

		if (project.config.exists("android.gradle-build-directory"))
		{
			outputDirectory = Path.combine(project.config.getString("android.gradle-build-directory"), project.app.file + "/app/outputs/apk/" + build);
		}
		else
		{
			outputDirectory = Path.combine(FileSystem.fullPath(targetDirectory), "bin/app/build/outputs/apk/" + build);
		}

		var apkPath = Path.combine(outputDirectory, project.app.file + "-" + build + ".apk");

		deviceID = AndroidHelper.install(project, apkPath, deviceID);
	}

	public override function rebuild():Void
	{
		var armv5 = (/*command == "rebuild" ||*/ ArrayTools.containsValue(project.architectures, Architecture.ARMV5)
			|| ArrayTools.containsValue(project.architectures, Architecture.ARMV6));
		var armv7 = (command == "rebuild" || ArrayTools.containsValue(project.architectures, Architecture.ARMV7));
		var arm64 = (command == "rebuild" || ArrayTools.containsValue(project.architectures, Architecture.ARM64));
		var x86 = (ArrayTools.containsValue(project.architectures, Architecture.X86));
		var x64 = (command == "rebuild" || ArrayTools.containsValue(project.architectures, Architecture.X64));

		var commands:Array<Array<String>> = [];
		var minSDKVer = 21;
		var platformNumberDefine = '-DPLATFORM_NUMBER=$minSDKVer';
		// Required for older ndk and gcc toolchain
		var platformDefine = '-DPLATFORM=android-$minSDKVer';

		if (armv5) commands.push(["-Dandroid", platformDefine]);
		if (armv7) commands.push(["-Dandroid", "-DHXCPP_ARMV7", platformDefine, platformNumberDefine]);
		if (arm64) commands.push(["-Dandroid", "-DHXCPP_ARM64", platformDefine, platformNumberDefine]);
		if (x86) commands.push(["-Dandroid", "-DHXCPP_X86", platformDefine, platformNumberDefine]);
		if (x64) commands.push(["-Dandroid", "-DHXCPP_X86_64", platformDefine, platformNumberDefine]);

		CPPHelper.rebuild(project, commands);
	}

	public override function run():Void
	{
		AndroidHelper.run(project.meta.packageName + "/" + project.meta.packageName + ".MainActivity", deviceID);
	}

	public override function trace():Void
	{
		AndroidHelper.trace(project, project.debug, deviceID);
	}

	public override function uninstall():Void
	{
		AndroidHelper.uninstall(project.meta.packageName, deviceID);
	}

	public override function update():Void
	{
		AssetHelper.processLibraries(project, targetDirectory);

		// project = project.clone ();

		// initialize (project);

		prepareEmbeddedAssets();

		var destination = targetDirectory + "/bin";
		var sourceSet = destination + "/app/src/main";
		System.mkdir(sourceSet);
		System.mkdir(sourceSet + "/res/drawable-ldpi/");
		System.mkdir(sourceSet + "/res/drawable-mdpi/");
		System.mkdir(sourceSet + "/res/drawable-hdpi/");
		System.mkdir(sourceSet + "/res/drawable-xhdpi/");

		if (project.targetFlags.exists("xml"))
		{
			project.haxeflags.push("-xml " + targetDirectory + "/types.xml");
		}

		if (project.targetFlags.exists("json"))
		{
			project.haxeflags.push("--json " + targetDirectory + "/types.json");
		}

		var context = project.templateContext;

		context.CPP_DIR = targetDirectory + "/obj";
		context.OUTPUT_DIR = targetDirectory;
		context.ANDROID_MINIMUM_SDK_VERSION = project.config.getInt("android.minimum-sdk-version", 21);
		context.ANDROID_TARGET_SDK_VERSION = project.config.getInt("android.target-sdk-version", 36);
		context.ANDROID_EXTENSIONS = project.config.getArrayString("android.extension");
		context.ANDROID_PERMISSIONS = project.config.getArrayString("android.permission", [
			"android.permission.WAKE_LOCK",
			"android.permission.INTERNET",
			"android.permission.VIBRATE",
			"android.permission.ACCESS_NETWORK_STATE"
		]);
		context.ANDROID_GRADLE_VERSION = project.config.getString("android.gradle-version", "8.11.1");
		context.ANDROID_GRADLE_PLUGIN = project.config.getString("android.gradle-plugin", "8.9.1");
		// The templates' < and >= compare text, where "10.0.0" comes before "4.0"
		context.ANDROID_GRADLE_PLUGIN_4_0 = compareVersions(context.ANDROID_GRADLE_PLUGIN, "4.0") >= 0;
		context.ANDROID_GRADLE_PLUGIN_7_1 = compareVersions(context.ANDROID_GRADLE_PLUGIN, "7.1") >= 0;
		context.ANDROID_GRADLE_PLUGIN_9_0 = compareVersions(context.ANDROID_GRADLE_PLUGIN, "9.0") >= 0;
		context.ANDROID_GRADLE_9_0 = compareVersions(context.ANDROID_GRADLE_VERSION, "9.0") >= 0;
		context.ANDROID_GRADLE_APPLY_PLUGIN = project.config.getArrayString("android.gradle-apply-plugin");
		context.ANDROID_USE_ANDROIDX = project.config.getString("android.useAndroidX", "true");
		context.ANDROID_ENABLE_JETIFIER = project.config.getString("android.enableJetifier", "false");
		context.ANDROID_GRADLE_PROPERTIES = project.config.getKeyValueArray("android.gradle-properties");
		context.ANDROID_DISPLAY_CUTOUT = project.config.getString("android.layoutInDisplayCutoutMode", "default");
		context.ANDROID_VULKAN = project.defines.exists("vulkan") && project.defines.exists("lime-vulkan");
		context.ANDROID_VULKAN_REQUIRED = project.config.getBool("android.vulkan-required", true);
		context.ANDROID_VULKAN_VERSION = project.config.getString("android.vulkan-version", "0x400003");

		context.ANDROID_MANIFEST = project.config.getKeyValueArray("android.manifest",
			{
				"android:versionCode": project.meta.buildNumber,
				"android:versionName": project.meta.version,
				"android:installLocation": project.config.getString("android.install-location", "auto")
			});
		context.ANDROID_MANIFEST_CHILDREN = project.config.get("android.manifest").xmlChildren;

		// Manifests copied from Lime 8.3 and earlier still name this
		context.ANDROID_INSTALL_LOCATION = "auto";
		for (attribute in (context.ANDROID_MANIFEST : Array<Dynamic>))
		{
			if (attribute.key == "android:installLocation" && attribute.value != null && attribute.value != "")
			{
				context.ANDROID_INSTALL_LOCATION = attribute.value;
			}
		}

		context.ANDROID_APPLICATION = project.config.getKeyValueArray("android.application",
			{
				"android:label": project.meta.title,
				"android:allowBackup": "true",
				"android:theme": "@android:style/Theme.NoTitleBar" + (project.window.fullscreen ? ".Fullscreen" : ""),
				"android:hardwareAccelerated": "true",
				// From API 36, large screens ignore the orientation lock of an app that is not a game
				"android:appCategory": "game"
			});
		context.ANDROID_APPLICATION_CHILDREN = project.config.get("android.application").xmlChildren;
		context.ANDROID_ACTIVITY = project.config.getKeyValueArray("android.activity",
			{
				"android:name": "MainActivity",
				"android:exported": "true",
				"android:launchMode": "singleTask",
				"android:label": project.meta.title,
				"android:configChanges": project.config.getArrayString("android.configChanges",
					[
						"layoutDirection",
						"locale",
						"orientation",
						"uiMode",
						"screenLayout",
						"screenSize",
						"smallestScreenSize",
						"keyboard",
						"keyboardHidden",
						"navigation"
					]).join("|"),
				"android:screenOrientation": project.window.orientation == PORTRAIT ? "sensorPortrait" : (project.window.orientation == LANDSCAPE ? "sensorLandscape" : null)
			});
		context.ANDROID_ACTIVITY_CHILDREN = project.config.get("android.activity").xmlChildren;
		context.ANDROID_ACCEPT_FILE_INTENT = project.config.getArrayString("android.accept-file-intent", []);

		if (!project.environment.exists("ANDROID_SDK") || !project.environment.exists("ANDROID_NDK_ROOT"))
		{
			var command = #if lime "lime" #else "hxp" #end;
			var toolsBase = Type.resolveClass("CommandLineTools");
			if (toolsBase != null) command = Reflect.field(toolsBase, "commandName");

			Log.error("You must define ANDROID_SDK and ANDROID_NDK_ROOT to target Android, please run '" + command + " setup android' first");
			Sys.exit(1);
		}
		else
		{
			var sdkPath = project.environment.get("ANDROID_SDK");
			if (!FileSystem.exists(sdkPath))
			{
				Log.error("The path specified for ANDROID_SDK does not exist: " + sdkPath);
				Sys.exit(1);
			}
			if (!FileSystem.isDirectory(sdkPath))
			{
				Log.error("The path specified for ANDROID_SDK must be a directory: " + sdkPath);
				Sys.exit(1);
			}
			var ndkPath = project.environment.get("ANDROID_NDK_ROOT");
			if (!FileSystem.exists(ndkPath))
			{
				Log.error("The path specified for ANDROID_NDK_ROOT does not exist: " + ndkPath);
				Sys.exit(1);
			}
			if (!FileSystem.isDirectory(ndkPath))
			{
				Log.error("The path specified for ANDROID_NDK_ROOT must be a directory: " + ndkPath);
				Sys.exit(1);
			}
		}

		if (project.config.exists("android.gradle-build-directory"))
		{
			context.ANDROID_GRADLE_BUILD_DIRECTORY = project.config.getString("android.gradle-build-directory");
		}

		if (project.config.exists("android.build-tools-version"))
		{
			context.ANDROID_BUILD_TOOLS_VERSION = project.config.getString("android.build-tools-version");
		}
		else
		{
			context.ANDROID_BUILD_TOOLS_VERSION = AndroidHelper.getBuildToolsVersion(project);
		}

		context.ANDROID_SDK_ESCAPED = StringTools.replace(context.ENV_ANDROID_SDK, "\\", "\\\\");
		context.ANDROID_NDK_ROOT_ESCAPED = StringTools.replace(context.ENV_ANDROID_NDK_ROOT, "\\", "\\\\");

		// we need to specify ndkVersion in build.gradle, and the value can be
		// found in the NDK's source.properties file
		var ndkSrcPropsPath = Path.join([context.ENV_ANDROID_NDK_ROOT, "source.properties"]);
		if (FileSystem.exists(ndkSrcPropsPath))
		{
			try
			{
				var srcProps = File.getContent(ndkSrcPropsPath);
				var lines = srcProps.split("\n");
				for (line in lines)
				{
					var parts = ~/\s+=\s+/.split(StringTools.trim(line));
					if (parts.length == 2 && parts[0] == "Pkg.Revision")
					{
						context.ANDROID_NDK_VERSION = parts[1];
					}
				}
			}
			catch (e:Dynamic) {}
		}

		if (Reflect.hasField(context, "KEY_STORE")) context.KEY_STORE = StringTools.replace(context.KEY_STORE, "\\", "\\\\");
		if (Reflect.hasField(context, "KEY_STORE_ALIAS")) context.KEY_STORE_ALIAS = StringTools.replace(context.KEY_STORE_ALIAS, "\\", "\\\\");
		if (Reflect.hasField(context, "KEY_STORE_PASSWORD")) context.KEY_STORE_PASSWORD = StringTools.replace(context.KEY_STORE_PASSWORD, "\\", "\\\\");
		if (Reflect.hasField(context,
			"KEY_STORE_ALIAS_PASSWORD")) context.KEY_STORE_ALIAS_PASSWORD = StringTools.replace(context.KEY_STORE_ALIAS_PASSWORD, "\\", "\\\\");

		var index = 1;
		context.ANDROID_LIBRARY_PROJECTS = [];

		for (dependency in project.dependencies)
		{
			if (dependency.path != ""
				&& FileSystem.exists(dependency.path)
				&& FileSystem.isDirectory(dependency.path)
				&& (FileSystem.exists(Path.combine(dependency.path, "project.properties"))
					|| FileSystem.exists(Path.combine(dependency.path, "build.gradle"))))
			{
				var name = dependency.name;
				if (name == "") name = "project" + index;

				context.ANDROID_LIBRARY_PROJECTS.push(
					{
						name: name,
						index: index,
						path: "deps/" + name,
						source: dependency.path
					});
				index++;
			}
		}

		// Written into the manifest's attributes, inside double quotes
		for (attributes in [context.ANDROID_APPLICATION, context.ANDROID_ACTIVITY])
		{
			for (attribute in (attributes : Array<Dynamic>))
			{
				if (attribute.value != null) attribute.value = StringTools.htmlEscape(Std.string(attribute.value), true);
			}
		}

		for (attribute in context.ANDROID_APPLICATION)
		{
			if (attribute.key == "android:icon")
			{
				context.HAS_ICON = true;
				break;
			}
		}

		if (context.HAS_ICON == null)
		{
			var iconTypes = ["ldpi", "mdpi", "hdpi", "xhdpi", "xxhdpi", "xxxhdpi"];
			var iconSizes = [36, 48, 72, 96, 144, 192];
			var icons = project.icons;

			if (!IconHelper.hasIcons(icons))
			{
				icons = [new Icon(System.findTemplate(project.templatePaths, "default/icon.svg"))];
			}
			for (i in 0...iconTypes.length)
			{
				// create multiple icons, only set "android:icon" once
				if (IconHelper.createIcon(icons, iconSizes[i], iconSizes[i], sourceSet + "/res/drawable-" + iconTypes[i] + "/icon.png")
					&& !context.HAS_ICON)
				{
					context.HAS_ICON = true;
					context.ANDROID_APPLICATION.push({key: "android:icon", value: "@drawable/icon"});
				}
			}

			IconHelper.createIcon(icons, 732, 412, sourceSet + "/res/drawable-xhdpi/ouya_icon.png");

			if (context.HAS_ICON) createAdaptiveIcon(icons, sourceSet + "/res");
		}

		var packageDirectory = project.meta.packageName;
		packageDirectory = sourceSet + "/java/" + packageDirectory.split(".").join("/");
		System.mkdir(packageDirectory);

		for (javaPath in project.javaPaths)
		{
			try
			{
				if (FileSystem.isDirectory(javaPath))
				{
					recursiveCopy(javaPath, sourceSet + "/java", context, true);
				}
				else
				{
					if (Path.extension(javaPath) == "jar")
					{
						copyIfNewer(javaPath, destination + "/app/libs/" + Path.withoutDirectory(javaPath));
					}
					else
					{
						copyIfNewer(javaPath, sourceSet + "/java/" + Path.withoutDirectory(javaPath));
					}
				}
			}
			catch (e:Dynamic) {}

			//	throw"Could not find javaPath " + javaPath +" required by extension.";

			// }
		}

		for (library in cast(context.ANDROID_LIBRARY_PROJECTS, Array<Dynamic>))
		{
			recursiveCopy(library.source, destination + "/deps/" + library.name, context, true);
		}

		ProjectHelper.recursiveSmartCopyTemplate(project, "android/template", destination, context);
		System.copyFileTemplate(project.templatePaths, "android/MainActivity.java", packageDirectory + "/MainActivity.java", context);
		ProjectHelper.recursiveSmartCopyTemplate(project, "haxe", targetDirectory + "/haxe", context);
		ProjectHelper.recursiveSmartCopyTemplate(project, "android/hxml", targetDirectory + "/haxe", context);

		for (asset in project.assets)
		{
			// An asset packed into its library's pack has no path, and no file of its own to copy (#2594)
			if (asset.type != AssetType.TEMPLATE && asset.targetPath != null)
			{
				asset.targetPath = asset.resourceName;
			}
		}

		copyProjectAssets(destination, sourceSet + "/assets/", context);
	}

	// Compares dotted version numbers part by part, as numbers, a missing part counting as 0
	private static function compareVersions(a:String, b:String):Int
	{
		var partsA = a.split(".");
		var partsB = b.split(".");

		for (i in 0...Std.int(Math.max(partsA.length, partsB.length)))
		{
			var x = i < partsA.length ? Std.parseInt(partsA[i]) : 0;
			var y = i < partsB.length ? Std.parseInt(partsB[i]) : 0;
			if (x == null) x = 0;
			if (y == null) y = 0;
			if (x != y) return x < y ? -1 : 1;
		}

		return 0;
	}

	/**
		Writes an adaptive icon, which launchers on Android 8 and later mask to their own shape, when the
		project gives a layer with `<icon path="" adaptive="foreground|background|monochrome" />`, or a
		background color with `<config:android adaptive-icon-background="#RRGGBB" />`. Its foreground is
		the application's icon, drawn in the middle 66 dp of 108 dp, the circle every mask keeps, unless a
		foreground layer is given, and its background is white unless a color or a background layer is. A
		square icon that fills its image still loses its corners to a round mask, so such an icon is better
		given as layers. The application's own
		icons stay for Android before 8, where the adaptive icon's directory doesn't apply.
	**/
	private function createAdaptiveIcon(icons:Array<Icon>, resDirectory:String):Void
	{
		var layers = new Map<String, Array<Icon>>();

		for (icon in project.icons)
		{
			if (icon.adaptive == null) continue;

			// Without the layer's name, so the icon tools take it as an icon
			var layer = icon.clone();
			layer.adaptive = null;

			if (!layers.exists(icon.adaptive)) layers.set(icon.adaptive, []);
			layers.get(icon.adaptive).push(layer);
		}

		var backgroundColor:String = project.config.getString("android.adaptive-icon-background", null);
		if (backgroundColor == "") backgroundColor = null;

		if (backgroundColor == null && !layers.keys().hasNext())
		{
			return;
		}

		if (backgroundColor != null && !~/^#([0-9a-fA-F]{3}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$/.match(backgroundColor))
		{
			Log.warn("Ignoring adaptive-icon-background=\"" + backgroundColor + "\", which should be a color such as #RRGGBB");
			backgroundColor = null;
		}

		// 108 dp at each density
		var densities = ["ldpi", "mdpi", "hdpi", "xhdpi", "xxhdpi", "xxxhdpi"];
		var sizes = [81, 108, 162, 216, 324, 432];

		for (i in 0...densities.length)
		{
			var directory = resDirectory + "/drawable-" + densities[i] + "/";

			if (layers.exists("foreground"))
			{
				IconHelper.createIcon(layers.get("foreground"), sizes[i], sizes[i], directory + "icon_foreground.png");
			}
			else
			{
				// The middle 66 dp, the circle every mask keeps
				IconHelper.createInsetIcon(icons, sizes[i], sizes[i], 66 / 108, directory + "icon_foreground.png");
			}

			if (layers.exists("background"))
			{
				IconHelper.createIcon(layers.get("background"), sizes[i], sizes[i], directory + "icon_background.png");
			}

			if (layers.exists("monochrome"))
			{
				IconHelper.createIcon(layers.get("monochrome"), sizes[i], sizes[i], directory + "icon_monochrome.png");
			}
		}

		var background = "@drawable/icon_background";

		if (!layers.exists("background"))
		{
			background = "@color/icon_background";
			System.mkdir(resDirectory + "/values");
			File.saveContent(resDirectory + "/values/icon_background.xml", "<?xml version=\"1.0\" encoding=\"utf-8\"?>
<resources>
	<color name=\"icon_background\">"
				+ (backgroundColor != null ? backgroundColor : "#FFFFFF") + "</color>
</resources>
");
		}

		var xml = "<?xml version=\"1.0\" encoding=\"utf-8\"?>
<adaptive-icon xmlns:android=\"http://schemas.android.com/apk/res/android\">
";
		xml += "	<background android:drawable=\"" + background + "\" />
";
		xml += "	<foreground android:drawable=\"@drawable/icon_foreground\" />
";
		if (layers.exists("monochrome")) xml += "	<monochrome android:drawable=\"@drawable/icon_monochrome\" />
";
		xml += "</adaptive-icon>
";

		// The same name as the icons for older Android, which @drawable/icon picks over on Android 8 and later
		System.mkdir(resDirectory + "/drawable-anydpi-v26");
		File.saveContent(resDirectory + "/drawable-anydpi-v26/icon.xml", xml);
	}
}
