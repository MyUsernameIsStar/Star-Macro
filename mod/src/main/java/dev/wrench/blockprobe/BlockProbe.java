package dev.wrench.blockprobe;

import com.mojang.logging.LogUtils;
import net.fabricmc.api.ClientModInitializer;
import net.fabricmc.fabric.api.client.event.lifecycle.v1.ClientTickEvents;
import net.minecraft.client.Minecraft;
import net.minecraft.client.multiplayer.ClientLevel;
import net.minecraft.client.player.LocalPlayer;
import net.minecraft.core.BlockPos;
import net.minecraft.core.registries.BuiltInRegistries;
import net.minecraft.world.level.block.state.BlockState;
import net.minecraft.world.phys.BlockHitResult;
import net.minecraft.world.phys.HitResult;
import org.slf4j.Logger;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.util.Locale;

/**
 * Read-only client mod. Every tick it casts a ray from the camera (longer than the normal reach) and writes
 * one line describing what the crosshair is on to %APPDATA%\WrenchMacros\mc_state.txt.
 * It never sends input, never changes the world and never aims.
 */
public final class BlockProbe implements ClientModInitializer {
    private static final Logger LOG = LogUtils.getLogger();
    private static final double FAR_RANGE = 64.0;
    private static final long HEARTBEAT_MS = 250;

    private Path file;
    private Path tmp;
    private String lastBody = "";
    private long lastWrite = 0;
    private boolean failedOnce = false;

    @Override
    public void onInitializeClient() {
        String base = System.getenv("APPDATA");
        Path dir = (base != null && !base.isBlank())
                ? Path.of(base, "WrenchMacros")
                : Path.of(System.getProperty("user.home"), ".wrench-macros");
        file = dir.resolve("mc_state.txt");
        tmp = dir.resolve("mc_state.tmp");
        try {
            Files.createDirectories(dir);
        } catch (IOException e) {
            LOG.error("BlockProbe cannot create {}", dir, e);
            return;
        }
        ClientTickEvents.END_CLIENT_TICK.register(this::tick);
        LOG.info("BlockProbe writes to {}", file);
    }

    private void tick(Minecraft mc) {
        String body = describe(mc);
        long now = System.currentTimeMillis();
        if (body.equals(lastBody) && now - lastWrite < HEARTBEAT_MS) {
            return;
        }
        lastBody = body;
        lastWrite = now;
        write("v=1;t=" + now + ";" + body);
    }

    /** Everything after the timestamp. Equal text means "nothing changed". */
    private String describe(Minecraft mc) {
        LocalPlayer player = mc.player;
        ClientLevel level = mc.level;
        if (player == null || level == null || mc.screen != null) {
            return "state=idle";
        }
        String view = String.format(Locale.ROOT, "yaw=%.2f;pitch=%.2f", player.getYRot(), player.getXRot());
        HitResult hit = player.pick(FAR_RANGE, 1.0F, false);
        if (!(hit instanceof BlockHitResult blockHit) || hit.getType() != HitResult.Type.BLOCK) {
            return "state=none;" + view;
        }
        BlockPos pos = blockHit.getBlockPos();
        BlockState state = level.getBlockState(pos);
        String id = BuiltInRegistries.BLOCK.getKey(state.getBlock()).toString();
        double dist = player.getEyePosition().distanceTo(blockHit.getLocation());
        double reach = player.blockInteractionRange();
        return String.format(Locale.ROOT,
                "state=block;id=%s;x=%d;y=%d;z=%d;dist=%.2f;reach=%.2f;inreach=%d;%s",
                id, pos.getX(), pos.getY(), pos.getZ(), dist, reach, dist <= reach ? 1 : 0, view);
    }

    /** Writes a temp file and renames it over the real one, so a reader never sees half a line. */
    private void write(String line) {
        try {
            Files.writeString(tmp, line, StandardCharsets.UTF_8);
            Files.move(tmp, file, StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE);
        } catch (IOException e) {
            if (!failedOnce) {
                failedOnce = true;
                LOG.warn("BlockProbe could not write {}: {}", file, e.toString());
            }
        }
    }
}
