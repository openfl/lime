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
	// Only the dispatchable ones, which are pointers on every build, go through uintptr_t
	public function testNonDispatchableHandlesAreNotCastThroughUintptr():Void
	{
		var source = File.getContent(Path.combine(LimeRepo.path(), "project/src/ExternalInterface.cpp"));
		var handleCast = ~/\((Vk[A-Za-z0-9]+)\)\s*\(uintptr_t\)\s*CombineVulkanHandle/;
		var dispatchable = ["VkInstance", "VkPhysicalDevice", "VkDevice", "VkQueue", "VkCommandBuffer"];
		var found = new Map<String, Int>();
		var position = 0;

		while (handleCast.matchSub(source, position))
		{
			var type = handleCast.matched(1);
			if (dispatchable.indexOf(type) == -1) found.set(type, (found.exists(type) ? found.get(type) : 0) + 1);
			var matched = handleCast.matchedPos();
			position = matched.pos + matched.len;
		}

		var described = [for (type in found.keys()) type + " " + found.get(type) + " times"];
		described.sort(Reflect.compare);
		Assert.equals("", described.join(", "), "non-dispatchable handles are cast through uintptr_t: " + described.join(", "));
	}

	// VK_INSTANCE_CREATE_ENUMERATE_PORTABILITY_BIT_KHR and VK_PRESENT_MODE_FIFO_RELAXED_KHR are enum values, which the
	// preprocessor never sees, so #ifdef on them was always false and the blocks under it were compiled out (#2692)
	public function testNoPreprocessorTestIsOnAVulkanEnumValue():Void
	{
		var source = File.getContent(Path.combine(LimeRepo.path(), "project/src/graphics/vulkan/VKRenderer.cpp"));
		var test = ~/#\s*if(n?def| defined)\s*\(?\s*(VK_[A-Z0-9_]+)/;
		var found = [];
		var position = 0;

		while (test.matchSub(source, position))
		{
			var name = test.matched(2);
			// Enum values carry their kind: _BIT_ and the mode, format and result prefixes. Extension names and
			// header versions (VK_KHR_..., VK_HEADER_VERSION) are macros
			if (~/_BIT_|^VK_(PRESENT_MODE|FORMAT|COLOR_SPACE|ERROR|SUCCESS|STRUCTURE_TYPE)_/.match(name)) found.push(name);
			var matched = test.matchedPos();
			position = matched.pos + matched.len;
		}

		Assert.equals("", found.join(", "), "VKRenderer.cpp tests enum values with the preprocessor: " + found.join(", "));
	}

	// VulkanRenderer read LIME_VULKAN_RENDERER_FAULT in every build and faked render failures when it was set, so a
	// variable left in a shell or a launcher made a released application report Vulkan errors (#2704). It is read
	// only where a test define is set, as the OpenGL context hook is behind LIME_CONTEXT_RECOVERY_TESTS
	public function testTheRendererFaultHookIsOnlyInTestBuilds():Void
	{
		var lines = File.getContent(Path.combine(LimeRepo.path(), "project/src/graphics/vulkan/VKRenderer.cpp")).split("\n");
		var conditions = [];

		for (line in lines)
		{
			var trimmed = StringTools.trim(line);

			if (~/^#\s*if/.match(trimmed))
			{
				conditions.push(trimmed);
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
					if (~/test|fault/i.match(condition)) guarded = true;
				}

				Assert.isTrue(guarded, "LIME_VULKAN_RENDERER_FAULT is read in every build, under " + (conditions.length == 0 ? "no condition" : conditions.join(" / ")));
				return;
			}
		}

		Assert.pass("VKRenderer.cpp no longer reads LIME_VULKAN_RENDERER_FAULT");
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
}
