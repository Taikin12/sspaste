package com.sspaste.platform;

public final class PlatformHolder {
	private static Platform platform;

	private PlatformHolder() {
	}

	public static void set(Platform value) {
		platform = value;
	}

	public static Platform get() {
		if (platform == null) {
			throw new IllegalStateException("SS Paste platform not initialised");
		}
		return platform;
	}
}
