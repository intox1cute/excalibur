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
				var full = StringTools.replace(sys.FileSystem.fullPath(path), "/", "\\");
				var code = loadNative(@:privateAccess full.bytes);
				result = switch (code) {
					case 1: "loaded " + full + ", DirectX 11 resize hook on";
					case 2: "already loaded";
					case 3: "loaded " + full;
					default: "could not load " + full + " (error " + (-code) + ")";
				}
				#else
				result = "needs a DirectX build";
				#end
			}
		}
		BootLog.log("special k: " + result);
	}
}
