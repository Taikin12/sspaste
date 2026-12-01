package com.sspaste.client;

import com.mojang.blaze3d.platform.NativeImage;
import net.minecraft.client.renderer.texture.DynamicTexture;

public final class LinearDynamicTexture extends DynamicTexture {
	public LinearDynamicTexture(NativeImage image) {
		super(image);
		// 1.21.1 has no per-texture sampler objects; linear filtering is the
		// default for GUI blits, so nothing else to do here.
	}
}
