package com.sspaste.fabric;

import com.sspaste.client.SSPasteClient;
import com.sspaste.platform.PlatformHolder;
import net.fabricmc.api.ClientModInitializer;

public final class SSPasteFabric implements ClientModInitializer {
	@Override
	public void onInitializeClient() {
		PlatformHolder.set(new FabricPlatform());
		SSPasteClient.init();
	}
}
