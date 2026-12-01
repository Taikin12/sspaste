package com.sspaste.fabric;

import com.sspaste.platform.Platform;
import java.nio.file.Path;
import net.fabricmc.loader.api.FabricLoader;

public final class FabricPlatform implements Platform {
	@Override
	public Path configDir() {
		return FabricLoader.getInstance().getConfigDir();
	}

	@Override
	public boolean isModLoaded(String id) {
		return FabricLoader.getInstance().isModLoaded(id);
	}

	@Override
	public void registerWorldUnload(Runnable action) {
		WorldUnloadWatcher.register(action);
	}

	@Override
	public String name() {
		return "Fabric";
	}
}
