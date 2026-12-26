package dev.wrench.blockprobe.mixin;

import dev.wrench.blockprobe.ParticleLog;
import net.minecraft.client.Minecraft;
import net.minecraft.client.multiplayer.ClientPacketListener;
import net.minecraft.network.protocol.game.ClientboundLevelParticlesPacket;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;

/** Read-only tap: copies what the particle packet says into ParticleLog and changes nothing. */
@Mixin(ClientPacketListener.class)
public abstract class ClientPacketListenerMixin {
    @Inject(method = "handleParticleEvent", at = @At("HEAD"))
    private void wrench$logParticles(ClientboundLevelParticlesPacket packet, CallbackInfo ci) {
        // The handler runs once on the network thread and again on the main thread; count only the main-thread run.
        if (Minecraft.getInstance().isSameThread()) {
            ParticleLog.record(packet);
        }
    }
}
