package com.sspaste.neoforge;

import com.sspaste.platform.Platform;
import java.nio.file.Path;
import net.neoforged.fml.ModList;
import net.neoforged.fml.loading.FMLPaths;
import net.neoforged.neoforge.client.event.ClientPlayerNetworkEvent;
import net.neoforged.neoforge.common.NeoForge;

public final class NeoForgePlatform implements Platform {
	@Override
	public Path configDir() {
		return FMLPaths.CONFIGDIR.get();
	}

	@Override
	public boolean isModLoaded(String id) {
		return ModList.get().isLoaded(id);
	}

	@Override
	public void registerWorldUnload(Runnable action) {
		NeoForge.EVENT_BUS.addListener((ClientPlayerNetworkEvent.LoggingOut event) -> action.run());
	}

	/** NeoForge reports the capture directly, so no mixin is needed for it. */
	public static void registerScreenshotHook() {
		NeoForge.EVENT_BUS.addListener((net.neoforged.neoforge.client.event.ScreenshotEvent event) ->
				com.sspaste.client.ScreenshotClipboard.onCaptured(event.getImage()));
	}

	@Override
	public String name() {
		return "NeoForge";
	}
}
