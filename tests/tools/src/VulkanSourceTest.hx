import hxp.Path;
import sys.FileSystem;
import sys.io.File;
import utest.Assert;
import utest.Test;

/**
	What the Vulkan sources and docs say, read from the files, for what a run on a 64-bit desktop can't show:
	32-bit handle casts, preprocessor guards that are always false, a test hook in release natives, and the
	API's experimental status.
**/
class VulkanSourceTest extends Test
{
	public function new()
	{
		super();
	}

	// Non-dispatchable handles (VkFence, VkDeviceMemory, VkBuffer and the rest) are uint64_t on 32-bit builds, and a
	// cast through uintptr_t dropped their high half, so the driver got back another handle than it gave (#2684).
	// Only the dispatchable ones, which are pointers on every build, go through uintptr_t, in any of the native sources
	public function testNonDispatchableHandlesAreNotCastThroughUintptr():Void
	{
		var handleCast = ~/\((Vk[A-Za-z0-9]+)\)\s*\(uintptr_t\)/;
		var dispatchable = ["VkInstance", "VkPhysicalDevice", "VkDevice", "VkQueue", "VkCommandBuffer"];
		var found = new Map<String, Int>();

		for (source in nativeSources())
		{
			var position = 0;
			while (handleCast.matchSub(source.text, position))
			{
				var type = handleCast.matched(1);
				var key = type + " in " + source.name;
				if (dispatchable.indexOf(type) == -1) found.set(key, (found.exists(key) ? found.get(key) : 0) + 1);
				var matched = handleCast.matchedPos();
				position = matched.pos + matched.len;
			}
		}

		var described = [for (type in found.keys()) type + " " + found.get(type) + " times"];
		described.sort(Reflect.compare);
		Assert.equals("", described.join(", "), "non-dispatchable handles are cast through uintptr_t: " + described.join(", "));
	}

	// VK_INSTANCE_CREATE_ENUMERATE_PORTABILITY_BIT_KHR and VK_PRESENT_MODE_FIFO_RELAXED_KHR are enum values, which the
	// preprocessor never sees, so #ifdef on them was always false and the blocks under it were compiled out (#2692), in
	// the renderer and in the managed API's instance flags in ExternalInterface.cpp alike
	public function testNoPreprocessorTestIsOnAVulkanEnumValue():Void
	{
		var test = ~/#\s*if(n?def| defined)\s*\(?\s*(VK_[A-Z0-9_]+)/;
		var found = [];

		for (source in nativeSources())
		{
			var position = 0;
			while (test.matchSub(source.text, position))
			{
				var name = test.matched(2);
				// Enum values carry their kind: _BIT_ and the mode, format and result prefixes. Extension names and
				// header versions (VK_KHR_..., VK_HEADER_VERSION) are macros
				if (~/_BIT_|^VK_(PRESENT_MODE|FORMAT|COLOR_SPACE|ERROR|SUCCESS|STRUCTURE_TYPE)_/.match(name)) found.push(name + " in " + source.name);
				var matched = test.matchedPos();
				position = matched.pos + matched.len;
			}
		}

		Assert.equals("", found.join(", "), "the native sources test enum values with the preprocessor: " + found.join(", "));
	}

	// Provisional extensions, such as VK_KHR_portability_subset, are named in vulkan_beta.h, which vulkan.h includes only
	// with VK_ENABLE_BETA_EXTENSIONS. Lime doesn't set it, so #ifdef on VK_KHR_PORTABILITY_SUBSET_EXTENSION_NAME was always
	// false, and devices that have the extension, as MoltenVK's do, were made without it, which they require, in the
	// renderer and the managed API alike. The names are read from vulkan_beta.h where SDL's copy of it is checked out
	public function testNoPreprocessorTestIsOnAProvisionalExtension():Void
	{
		var provisional = ["VK_KHR_PORTABILITY_SUBSET_EXTENSION_NAME"];
		var beta = Path.combine(LimeRepo.path(), "project/lib/sdl/src/video/khronos/vulkan/vulkan_beta.h");

		if (FileSystem.exists(beta))
		{
			var define = ~/#define\s+(VK_[A-Z0-9_]+_EXTENSION_NAME)\b/;
			var text = File.getContent(beta);
			var position = 0;

			while (define.matchSub(text, position))
			{
				if (provisional.indexOf(define.matched(1)) == -1) provisional.push(define.matched(1));
				var matched = define.matchedPos();
				position = matched.pos + matched.len;
			}
		}

		var test = ~/#\s*if(n?def| defined)\s*\(?\s*(VK_[A-Z0-9_]+)/;
		var found = [];

		for (source in nativeSources())
		{
			var text = withoutComments(source.text);
			var position = 0;

			while (test.matchSub(text, position))
			{
				if (provisional.indexOf(test.matched(2)) > -1) found.push(test.matched(2) + " in " + source.name);
				var matched = test.matchedPos();
				position = matched.pos + matched.len;
			}
		}

		Assert.equals("", found.join(", "), "the native sources test provisional extension names, which are never defined: " + found.join(", "));
	}

	// VulkanRenderer read LIME_VULKAN_RENDERER_FAULT in every build and faked render failures when it was set, so a
	// variable left in a shell or a launcher made a released application report Vulkan errors (#2704). It is read
	// only where a test define is set, as the OpenGL context hook is behind LIME_CONTEXT_RECOVERY_TESTS
	public function testTheRendererFaultHookIsOnlyInTestBuilds():Void
	{
		var lines = File.getContent(Path.combine(LimeRepo.path(), "project/src/graphics/vulkan/VKRenderer.cpp")).split("\n");
		// Each open #if, and whether an #else or #elif of it has been passed, after which its condition no longer holds
		var conditions:Array<{text:String, passed:Bool}> = [];

		for (line in lines)
		{
			var trimmed = StringTools.trim(line);

			if (~/^#\s*if/.match(trimmed))
			{
				conditions.push({text: trimmed, passed: false});
			}
			else if (~/^#\s*(else|elif)/.match(trimmed) && conditions.length > 0)
			{
				conditions[conditions.length - 1].passed = true;
			}
			else if (~/^#\s*endif/.match(trimmed))
			{
				conditions.pop();
			}
			else if (trimmed.indexOf("LIME_VULKAN_RENDERER_FAULT") > -1 && trimmed.indexOf("getenv") > -1)
			{
				var guarded = false;
				for (condition in conditions)
				{
					if (!condition.passed && ~/test|fault/i.match(condition.text)) guarded = true;
				}

				var described = [for (condition in conditions) condition.text + (condition.passed ? " (its #else)" : "")];
				Assert.isTrue(guarded, "LIME_VULKAN_RENDERER_FAULT is read in every build, under " + (described.length == 0 ? "no condition" : described.join(" / ")));
				return;
			}
		}

		// Nothing to guard once the variable isn't read
		Assert.pass();
	}

	// Vulkan ships as experimental in 8.4, which only VK and VulkanRenderContext said, so the README and the docs of
	// the 36 other classes gave no sign the API may change in a minor release (#2702)
	public function testTheVulkanAPISaysItIsExperimental():Void
	{
		var missing = [];
		var directory = Path.combine(LimeRepo.path(), "src/lime/graphics/vulkan");

		for (name in FileSystem.readDirectory(directory))
		{
			if (!StringTools.endsWith(name, ".hx")) continue;

			var source = File.getContent(Path.combine(directory, name));
			var type = ~/(^|\n)\s*(@:[^\n]*\n\s*)*(extern\s+)?(class|abstract|enum|typedef|interface)\s+([A-Za-z0-9_]+)/;
			if (!type.match(source)) continue;

			// The doc comment just before the first type
			var before = source.substring(0, type.matchedPos().pos);
			var start = before.lastIndexOf("/**");
			var doc = start > -1 && before.indexOf("*/", start) > -1 ? before.substring(start) : "";
			if (doc.toLowerCase().indexOf("experimental") == -1) missing.push(name);
		}

		missing.sort(Reflect.compare);
		Assert.equals("", missing.join(", "), missing.length + " files' type docs don't say the Vulkan API is experimental: " + missing.join(", "));

		// The README's Vulkan paragraph is its lines about "Vulkan support"
		var lines = [for (line in File.getContent(Path.combine(LimeRepo.path(), "README.md")).split("\n")) if (line.indexOf("Vulkan support") > -1) line];
		Assert.isTrue(lines.length > 0, "the README says nothing about Vulkan support");
		Assert.isTrue(lines.join("\n").toLowerCase().indexOf("experimental") > -1, "the README's Vulkan paragraph doesn't say it is experimental");
	}

	// VulkanRenderer made its surface once, in Create, destroyed it only on shutdown, and named VK_ERROR_SURFACE_LOST_KHR
	// only in its table of error names. On Android, pausing the application destroys the window the surface was made
	// from, so after resuming the renderer went on with a surface for a window that was gone and stayed black (#2686).
	// A lost surface is handled, and the surface is made again after Create. No Android device runs here, so this
	// reads the renderer; a fix that names its functions otherwise updates the names here
	public function testTheRendererMakesItsSurfaceAgainOnceItIsLost():Void
	{
		var source = withoutComments(File.getContent(Path.combine(LimeRepo.path(), "project/src/graphics/vulkan/VKRenderer.cpp")));

		var handled = [for (line in source.split("\n")) if (line.indexOf("VK_ERROR_SURFACE_LOST_KHR") > -1 && line.indexOf("return \"VK_ERROR_SURFACE_LOST_KHR\"") == -1) line];
		Assert.isTrue(handled.length > 0, "VKRenderer.cpp names VK_ERROR_SURFACE_LOST_KHR only in its table of error names, so a lost surface is never handled");

		var create = source.indexOf("bool VulkanRenderer::Create (");
		Assert.isTrue(create > -1, "VKRenderer.cpp has no VulkanRenderer::Create, where the surface was first made");
		if (create == -1) return;

		var createEnd = source.indexOf("\n\t}", create);
		var call = ~/(^|[^A-Za-z0-9_:])(CreateSurface|RecreateSurface)\s*\(/;
		var outside = 0;
		var position = 0;

		while (call.matchSub(source, position))
		{
			var at = call.matchedPos();
			if (at.pos < create || at.pos > createEnd) outside++;
			position = at.pos + at.len;
		}

		Assert.isTrue(outside > 0, "VKRenderer.cpp makes its surface only in Create, so a surface lost with its window is never made again");
	}

	/** `text` without its line and block comments, so a comment naming a call isn't read as the call **/
	private static function withoutComments(text:String):String
	{
		return ~/\/\/[^\n]*/g.replace(~/\/\*[\s\S]*?\*\//g.replace(text, " "), "");
	}

	/** The name and text of every .cpp and .mm file under project/src **/
	private static function nativeSources(?directory:String, ?found:Array<{name:String, text:String}>):Array<{name:String, text:String}>
	{
		if (directory == null) directory = Path.combine(LimeRepo.path(), "project/src");
		if (found == null) found = [];

		for (name in sys.FileSystem.readDirectory(directory))
		{
			var path = Path.combine(directory, name);
			if (sys.FileSystem.isDirectory(path)) nativeSources(path, found);
			else if (StringTools.endsWith(name, ".cpp") || StringTools.endsWith(name, ".mm")) found.push({name: name, text: File.getContent(path)});
		}

		return found;
	}
}
