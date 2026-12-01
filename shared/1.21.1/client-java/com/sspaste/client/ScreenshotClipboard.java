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
			SSPasteClient.LOGGER.debug("Could not copy screenshot to the clipboard", t);
		}
	}

	private static BufferedImage toBuffered(NativeImage image) {
		int width = image.getWidth();
		int height = image.getHeight();
		BufferedImage out = new BufferedImage(width, height, BufferedImage.TYPE_INT_ARGB);
		for (int y = 0; y < height; y++) {
			for (int x = 0; x < width; x++) {
				int abgr = image.getPixelRGBA(x, y);
				int a = (abgr >>> 24) & 0xFF;
				int b = (abgr >>> 16) & 0xFF;
				int g = (abgr >>> 8) & 0xFF;
				int r = abgr & 0xFF;
				out.setRGB(x, y, (a << 24) | (r << 16) | (g << 8) | b);
			}
		}
		return out;
	}
}
