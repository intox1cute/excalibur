package port.engine;

class RendererStart {
	static inline var FAILED = 0x0BAD3D11;

	public static function presentFailed(error:Dynamic):Bool {
		if (Display.renderer != "dx12" || Sys.getEnv("BH_PORT_MARKER") == null) return false;
		var message = Std.string(error);
		if (!~/DXERROR (80004005|887A000[567])\b/i.match(message)) return false;
		var path = HeapsMain.settingsPath();
		var settings = EngineSettings.load(path);
		settings.renderer = "dx11";
		var saved = settings.save(path);
		BootLog.log("DirectX 12 frame submission failed: " + message + (saved ? "; next launch: DirectX 11" : ""));
		BootLog.flush();
		var flags = new haxe.EnumFlags<hl.UI.DialogFlags>();
		flags.set(IsError);
		hl.UI.dialog("Brawlhalla", "DirectX 12 stopped during rendering. "
			+ (saved ? "Restart the game to use DirectX 11." : "Select DirectX 11 in the launcher and restart.")
			+ "\n\n" + message, flags);
		Sys.exit(FAILED);
		return true;
	}

	public static function failed(error:String):Bool {
		if (error.indexOf("DirectX") < 0 && error.indexOf("DXError") < 0) return false;
		if (Sys.getEnv("BH_PORT_MARKER") == null) return false;
		BootLog.log("renderer failed: " + error);
		if (Sys.getEnv("EXCALIBUR_RENDERER_RETRY") != "1") {
			var flags = new haxe.EnumFlags<hl.UI.DialogFlags>();
			flags.set(IsError);
			hl.UI.dialog("Brawlhalla",
				"Brawlhalla could not start its graphics on this PC.\n\nUpdating your graphics driver usually fixes this. "
				+ "You can also pick another renderer in the Excalibur app.\n\n" + error, flags);
		}
		Sys.exit(FAILED);
		return true;
	}
}
