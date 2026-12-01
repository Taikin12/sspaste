package com.sspaste.client;

import com.mojang.blaze3d.platform.NativeImage;
import java.awt.image.BufferedImage;
import java.io.File;
import java.util.Locale;
import javax.imageio.ImageIO;

public final class ScreenshotClipboard {
	private ScreenshotClipboard() {
	}

	public static boolean enabled() {
		SSPasteConfig config = SSPasteClient.config();
		return config == null || config.copyScreenshotToClipboard;
	}

	/** Fabric path: called after the screenshot file has been written. */
	public static void onSaved(File file) {
		if (!enabled() || file == null) {
			return;
		}
		String name = file.getName().toLowerCase(Locale.ROOT);
		File parent = file.getParentFile();
		if (!name.endsWith(".png") || parent == null || !parent.getName().equalsIgnoreCase("screenshots")) {
			return;
		}
		try {
			BufferedImage image = ImageIO.read(file);
			if (image != null) {
				ClipboardImages.write(image);
			}
		} catch (Exception e) {
			SSPasteClient.LOGGER.debug("Could not copy screenshot to the clipboard: {}", file, e);
		}
	}

	/** NeoForge path: the image is handed over before it is written. */
	public static void onCaptured(NativeImage image) {
		if (!enabled() || image == null) {
			return;
		}
		try {
			BufferedImage buffered = toBuffered(image);
			ClipboardImages.write(buffered);
		} catch (Throwable t) {
			SSPasteClient.LOGGER.warn("Could not copy screenshot to the clipboard", t);
		}
	}

	private static BufferedImage toBuffered(NativeImage image) throws java.io.IOException {
		// Round-trip through a PNG: NativeImage pixel order differs between
		// versions, and this keeps the conversion off the per-pixel JNI path.
		File temp = File.createTempFile("sspaste-shot", ".png");
		try {
			image.writeToFile(temp);
			BufferedImage out = ImageIO.read(temp);
			if (out == null) {
				throw new java.io.IOException("could not decode the screenshot");
			}
			return out;
		} finally {
			temp.delete();
		}
	}
}
