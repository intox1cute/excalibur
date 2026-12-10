package port.engine;

class SpecialK {
	public static var result(default, null):Null<String> = null;

	#if hldx
	@:hlNative("bhsound", "special_k_load") static function loadNative(path:hl.Bytes):Int return 0;
	#end

	public static function dllPath():Null<String> {
		var custom = Sys.getEnv("EXCALIBUR_SPECIALK_DLL");
		if (custom != null && custom != "") return custom;
		var local = Sys.getEnv("LOCALAPPDATA");
		if (local == null || local == "") return null;
		return haxe.io.Path.join([local, "Excalibur", "SpecialK", "SpecialK64.dll"]);
	}

	public static function wanted(settings:EngineSettings, renderer:String):Bool {
		return settings.specialK && (renderer == "dx11" || renderer == "dx12");
	}

	static function localWrapper(path:String):String {
		var custom = Sys.getEnv("EXCALIBUR_SPECIALK_DLL");
		if (custom != null && custom != "") return path;
		var wrapper = haxe.io.Path.join([haxe.io.Path.directory(path), "dxgi.dll"]);
		var source = sys.io.File.getBytes(path);
		if (!sys.FileSystem.exists(wrapper) || source.compare(sys.io.File.getBytes(wrapper)) != 0) {
			var staging = wrapper + "." + Std.random(0x3fffffff) + ".tmp";
			try {
				sys.io.File.saveBytes(staging, source);
				// Windows rename cannot replace an existing DLL.
				if (sys.FileSystem.exists(wrapper)) sys.FileSystem.deleteFile(wrapper);
				sys.FileSystem.rename(staging, wrapper);
			} catch (e:Dynamic) {
				if (sys.FileSystem.exists(staging)) sys.FileSystem.deleteFile(staging);
				throw e;
			}
		}
		return wrapper;
	}

	public static function load(settingsPath:String):Void {
		var settings = EngineSettings.load(settingsPath);
		if (!settings.specialK) return;
		if (!wanted(settings, Display.renderer)) {
			result = "off for the " + Display.renderer + " renderer";
		} else {
			var path = dllPath();
			if (path == null || !sys.FileSystem.exists(path)) {
				result = "not found at " + path;
			} else {
				#if hldx
				try {
					var full = StringTools.replace(sys.FileSystem.fullPath(localWrapper(path)), "/", "\\");
					var code = loadNative(@:privateAccess full.bytes);
					result = switch (code) {
						case 1: "loaded " + full + ", DirectX 11 resize hook available";
						case 2: "already loaded";
						case 3: "loaded " + full;
						default: "could not load " + full + " (error " + (-code) + ")";
					}
				} catch (e:Dynamic) {
					result = "could not prepare the DXGI wrapper: " + Std.string(e);
				}
				#else
				result = "needs a DirectX build";
				#end
			}
		}
		BootLog.log("special k: " + result);
	}
}
