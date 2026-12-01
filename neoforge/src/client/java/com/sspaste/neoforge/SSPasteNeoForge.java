package com.sspaste.neoforge;

import com.sspaste.client.SSPasteClient;
import com.sspaste.client.SSPasteConfigScreen;
import com.sspaste.platform.PlatformHolder;
import net.neoforged.api.distmarker.Dist;
import net.neoforged.bus.api.IEventBus;
import net.neoforged.fml.ModContainer;
import net.neoforged.fml.common.Mod;
import net.neoforged.neoforge.client.gui.IConfigScreenFactory;

@Mod(value = "sspaste", dist = Dist.CLIENT)
public final class SSPasteNeoForge {
	public SSPasteNeoForge(IEventBus modBus, ModContainer container) {
		PlatformHolder.set(new NeoForgePlatform());
		NeoForgePlatform.registerScreenshotHook();
		SSPasteClient.init();
		container.registerExtensionPoint(IConfigScreenFactory.class,
				(mc, parent) -> SSPasteConfigScreen.create(parent));
	}
}
