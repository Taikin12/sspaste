package com.sspaste.platform;

import java.nio.file.Path;

/**
 * Small surface that differs between Fabric and NeoForge. Everything that
 * touches the loader lives behind this so the rest of the mod is shared.
 */
public interface Platform {
	Path configDir();

	boolean isModLoaded(String id);

	/** Register "clear cached textures when leaving a world". */
	void registerWorldUnload(Runnable action);

	/** Human readable loader name, for logs. */
	String name();
}
