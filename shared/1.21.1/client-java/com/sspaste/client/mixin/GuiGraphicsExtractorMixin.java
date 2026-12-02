package com.sspaste.client.mixin;

import com.sspaste.client.SSPasteClient;
import com.sspaste.client.SSPasteConfig;
import com.sspaste.client.SSPasteTextures;
import com.sspaste.client.SSPasteUrls;
import java.util.ArrayList;
import java.util.List;
import net.minecraft.client.gui.Font;
import net.minecraft.client.gui.GuiGraphics;
import net.minecraft.network.chat.Component;
import net.minecraft.network.chat.Style;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;

/** 1.21.1 calls this GuiGraphics (26.3 renamed it GuiGraphicsExtractor). */
@Mixin(GuiGraphics.class)
public abstract class GuiGraphicsExtractorMixin {
	private static final int MAX_IMAGES = 4;

	@Inject(
			method = "renderComponentHoverEffect(Lnet/minecraft/client/gui/Font;Lnet/minecraft/network/chat/Style;II)V",
			at = @At("HEAD"),
			cancellable = true)
	private void sspaste$renderImageTooltip(Font font, Style style, int mouseX, int mouseY, CallbackInfo ci) {
		SSPasteConfig config = SSPasteClient.config();
		if (config != null && !config.showChatImagePreviews) {
			return;
		}

		String url = SSPasteUrls.hoveredImageUrl(style);
		if (url == null) {
			return;
		}

		SSPasteTextures.Gallery gallery = SSPasteTextures.getGallery(url);
		if (gallery == null) {
			return;
		}

		List<SSPasteTextures.Entry> ready = new ArrayList<>();
		for (SSPasteTextures.Entry entry : gallery.entries()) {
			if (entry.isReady() && entry.id() != null) {
				ready.add(entry);
			}
		}
		if (ready.isEmpty()) {
			return;
		}

		int count = Math.min(MAX_IMAGES, ready.size());
		int maxDisplayWidth = config == null ? 160 : config.chatImagePreviewWidth;
		int maxDisplayHeight = config == null ? 100 : config.chatImagePreviewHeight;

		// Fit each image inside the configured bounds, then size the frame to the
		// images themselves instead of a fixed cell so the border hugs the picture.
		int[] drawWidths = new int[count];
		int[] drawHeights = new int[count];
		for (int i = 0; i < count; i++) {
			SSPasteTextures.Entry entry = ready.get(i);
			double scale = Math.min(1.0, Math.min((double) maxDisplayWidth / entry.width(),
					(double) maxDisplayHeight / entry.height()));
			drawWidths[i] = Math.max(1, (int) Math.round(entry.width() * scale));
			drawHeights[i] = Math.max(1, (int) Math.round(entry.height() * scale));
		}

		int gap = 4;
		int columns = count == 1 ? 1 : 2;
		int rows = (count + columns - 1) / columns;
		int cellWidth = 0;
		int cellHeight = 0;
		for (int i = 0; i < count; i++) {
			cellWidth = Math.max(cellWidth, drawWidths[i]);
			cellHeight = Math.max(cellHeight, drawHeights[i]);
		}
		int gridWidth = columns * cellWidth + (columns - 1) * gap;
		int gridHeight = rows * cellHeight + (rows - 1) * gap;

		GuiGraphics graphics = (GuiGraphics) (Object) this;
		int x = mouseX + 12;
		int y = mouseY - 12;
		if (x + gridWidth + 8 > graphics.guiWidth()) {
			x = graphics.guiWidth() - gridWidth - 8;
		}
		if (y + gridHeight + 8 > graphics.guiHeight()) {
			y = graphics.guiHeight() - gridHeight - 8;
		}
		x = Math.max(4, x);
		y = Math.max(4, y);

		graphics.pose().pushPose();
		int z = 400;
		graphics.fill(x - 4, y - 4, x + gridWidth + 4, y + gridHeight + 4, 0xF0100010);
		graphics.fill(x - 4, y - 4, x + gridWidth + 4, y - 3, 0xFF7F3FBF);
		graphics.fill(x - 4, y + gridHeight + 3, x + gridWidth + 4, y + gridHeight + 4, 0xFF7F3FBF);
		graphics.fill(x - 4, y - 4, x - 3, y + gridHeight + 4, 0xFF7F3FBF);
		graphics.fill(x + gridWidth + 3, y - 4, x + gridWidth + 4, y + gridHeight + 4, 0xFF7F3FBF);

		for (int i = 0; i < count; i++) {
			SSPasteTextures.Entry entry = ready.get(i);
			int column = i % columns;
			int row = i / columns;
			int cellX = x + column * (cellWidth + gap);
			int cellY = y + row * (cellHeight + gap);
			int drawWidth = drawWidths[i];
			int drawHeight = drawHeights[i];
			int drawX = cellX + (cellWidth - drawWidth) / 2;
			int drawY = cellY + (cellHeight - drawHeight) / 2;
			graphics.blit(entry.id(), drawX, drawY, drawWidth, drawHeight, 0.0f, 0.0f,
					entry.width(), entry.height(), entry.width(), entry.height());
		}

		int extra = Math.max(0, gallery.totalCount() - count);
		if (extra > 0) {
			Component label = Component.literal("+" + extra);
			int textWidth = font.width(label);
			int textX = x + gridWidth - textWidth - 4;
			int textY = y + gridHeight - font.lineHeight - 2;
			graphics.fill(textX - 2, textY - 1, textX + textWidth + 2, textY + font.lineHeight, 0xC0000000);
			graphics.drawString(font, label, textX, textY, 0xFFFFFFFF);
		}
		graphics.pose().popPose();

		ci.cancel();
	}
}
