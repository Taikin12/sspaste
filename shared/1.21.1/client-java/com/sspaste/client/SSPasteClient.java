package com.sspaste.client;

import java.awt.image.BufferedImage;
import java.util.Optional;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.atomic.AtomicBoolean;
import com.sspaste.platform.PlatformHolder;
import net.minecraft.ChatFormatting;
import net.minecraft.client.Minecraft;
import net.minecraft.client.gui.screens.ChatScreen;
import net.minecraft.network.chat.Component;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

public final class SSPasteClient {
	public static final String MOD_ID = "sspaste";
	public static final Logger LOGGER = LoggerFactory.getLogger(MOD_ID);

	private static final AtomicBoolean BUSY = new AtomicBoolean();
	private static final ExecutorService UPLOADER = Executors.newSingleThreadExecutor(r -> {
		Thread thread = new Thread(r, "sspaste-upload");
		thread.setDaemon(true);
		return thread;
	});

	private static SSPasteConfig config;

	public static void init() {
		// Minecraft's Main sets java.awt.headless=true before mods load, which
		// leaves AWT with a HeadlessToolkit whose getSystemClipboard() throws.
		// Turn it back off as early as possible so the clipboard is usable.
		ClipboardImages.ensureHeadful();

		config = SSPasteConfig.load();
		SSPasteHistory.load();

		PlatformHolder.get().registerWorldUnload(() -> Minecraft.getInstance().execute(SSPasteTextures::clear));

		String host = config.resolvedUploader();
		if (host.equals("catbox")) {
			LOGGER.info("SS Paste ready (catbox.moe, no token required)");
		} else {
			LOGGER.info("SS Paste ready ({})", host);
		}
	}

	public static SSPasteConfig config() {
		return config;
	}

	public static boolean tryPasteImage(ChatScreen screen) {
		if (BUSY.get()) {
			feedback(Component.translatable("sspaste.busy").withStyle(ChatFormatting.YELLOW));
			return true;
		}

		Optional<BufferedImage> found = ClipboardImages.read();
		if (found.isEmpty()) {
			return false;
		}
		if (!BUSY.compareAndSet(false, true)) {
			feedback(Component.translatable("sspaste.busy").withStyle(ChatFormatting.YELLOW));
			return true;
		}

		BufferedImage image = found.get();
		long maxBytes = config == null ? 10L * 1024L * 1024L : config.maxUploadBytes();
		SSPasteConfig cfg = config;
		String expectedHost = cfg == null ? "gzo" : cfg.resolvedUploader();

		feedback(Component.translatable("sspaste.uploading").withStyle(ChatFormatting.GRAY));

		UPLOADER.submit(() -> {
			try {
				byte[] png = ImageUploader.encodeForUpload(image, maxBytes);
				UploadResult result = ImageUploader.upload(png, cfg);
				Minecraft.getInstance().execute(() -> onUploaded(result, expectedHost));
			} catch (Throwable t) {
				LOGGER.warn("Image upload failed", t);
				String reason = t.getMessage() == null || t.getMessage().isBlank()
						? t.getClass().getSimpleName()
						: t.getMessage();
				Minecraft.getInstance().execute(() -> onFailed(reason));
			}
		});

		return true;
	}

	private static void onUploaded(UploadResult result, String expectedHost) {
		BUSY.set(false);
		SSPasteHistory.add(result);
		if (expectedHost != null && !expectedHost.equals(result.host())) {
			feedback(Component.translatable("sspaste.upload_fallback", expectedHost, result.host())
					.withStyle(ChatFormatting.YELLOW));
		}

		feedback(Component.translatable("sspaste.uploaded_chat", result.url())
				.withStyle(ChatFormatting.DARK_GRAY));

		Minecraft minecraft = Minecraft.getInstance();
		ChatScreen open = minecraft.screen instanceof ChatScreen chat ? chat : null;
		if (open == null) {
			// The chat was closed before the upload finished, so the paste is
			// treated as cancelled. The upload still lands in the history tab.
			return;
		}
		((com.sspaste.client.mixin.ChatScreenAccessor) open).sspaste$input().insertText(result.url());
	}

	private static void onFailed(String reason) {
		BUSY.set(false);
		feedback(Component.translatable("sspaste.failed", reason).withStyle(ChatFormatting.RED));
	}

	private static boolean showFeedback() {
		return config == null || config.showChatFeedback;
	}

	private static void feedback(Component message) {
		if (showFeedback()) {
			Minecraft.getInstance().gui.getChat().addMessage(message);
		}
	}
}
