package com.sspaste.client.mixin;

import com.sspaste.client.SSPasteClient;
import net.minecraft.client.gui.screens.ChatScreen;
import org.lwjgl.glfw.GLFW;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfoReturnable;

@Mixin(ChatScreen.class)
public abstract class ChatScreenMixin {
	@Inject(method = "keyPressed(III)Z", at = @At("HEAD"), cancellable = true)
	private void sspaste$pasteImage(int keyCode, int scanCode, int modifiers, CallbackInfoReturnable<Boolean> cir) {
		boolean paste = keyCode == GLFW.GLFW_KEY_V
				&& (modifiers & GLFW.GLFW_MOD_CONTROL) != 0
				&& (modifiers & GLFW.GLFW_MOD_SHIFT) == 0
				&& (modifiers & GLFW.GLFW_MOD_ALT) == 0;
		if (!paste) {
			return;
		}
		if (SSPasteClient.tryPasteImage((ChatScreen) (Object) this)) {
			cir.setReturnValue(true);
		}
	}
}
