package com.sspaste.fabric;

import java.util.ArrayList;
import java.util.List;
import net.fabricmc.fabric.api.client.event.lifecycle.v1.ClientTickEvents;
import net.minecraft.client.Minecraft;

/**
 * Runs callbacks when the client leaves a world. Uses a tick event so it does
 * not depend on the networking module, which some Fabric API versions ship
 * with Yarn-named signatures.
 */
final class WorldUnloadWatcher {
	private static final List<Runnable> CALLBACKS = new ArrayList<>();
	private static boolean wasInWorld;

	private WorldUnloadWatcher() {
	}

	static void register(Runnable action) {
		CALLBACKS.add(action);
		if (CALLBACKS.size() == 1) {
			ClientTickEvents.END_CLIENT_TICK.register(WorldUnloadWatcher::tick);
		}
	}

	private static void tick(Minecraft client) {
		boolean inWorld = client.level != null && client.player != null;
		if (wasInWorld && !inWorld) {
			for (Runnable callback : CALLBACKS) {
				callback.run();
			}
		}
		wasInWorld = inWorld;
	}
}
