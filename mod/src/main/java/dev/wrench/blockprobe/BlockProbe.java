package dev.wrench.blockprobe;

import com.mojang.logging.LogUtils;
import net.fabricmc.api.ClientModInitializer;
import net.fabricmc.fabric.api.client.event.lifecycle.v1.ClientTickEvents;
import net.minecraft.client.Minecraft;
import net.minecraft.client.multiplayer.ClientLevel;
import net.minecraft.client.player.LocalPlayer;
import net.minecraft.core.BlockPos;
import net.minecraft.core.Direction;
import net.minecraft.core.registries.BuiltInRegistries;
import net.minecraft.world.level.block.Block;
import net.minecraft.world.level.block.state.BlockState;
import net.minecraft.world.phys.BlockHitResult;
import net.minecraft.world.phys.HitResult;
import net.minecraft.world.phys.Vec3;
import org.slf4j.Logger;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashSet;
import java.util.IdentityHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Set;

/**
 * Read-only client mod. It never sends input, never changes the world and never aims. It writes two files into
 * %APPDATA%\WrenchMacros:
 * <ul>
 *   <li>mc_state.txt: one line, every tick. What the crosshair is on (also beyond reach) plus the camera.</li>
 *   <li>mc_blocks.txt: four times a second. The blocks around the player: G (mineable and a face points at
 *       you), Y (mineable but covered), R (bedrock with a free face toward you). Every row carries a mask of its
 *       free faces: bit 0 is -x, 1 is +x, 2 is -y, 3 is +y, 4 is -z, 5 is +z.</li>
 * </ul>
 * What counts as mineable is read from mc_wanted.txt (one block name per line, written by the macro).
 */
public final class BlockProbe implements ClientModInitializer {
    private static final Logger LOG = LogUtils.getLogger();

    private static final double FAR_RANGE = 64.0;
    private static final long HEARTBEAT_MS = 250;
    private static final int SCAN_EVERY_TICKS = 5;
    private static final int RADIUS_H = 14;
    private static final int RADIUS_V = 7;
    private static final double RED_RADIUS = 8.0;
    private static final int MAX_WANTED_ROWS = 300;
    private static final int MAX_RED_ROWS = 150;
    private static final double FACE_INSET = 0.49;

    private record Row(char kind, int x, int y, int z, double dist, int mask, double ax, double ay, double az) {}

    private Path stateFile;
    private Path stateTmp;
    private Path blocksFile;
    private Path blocksTmp;
    private Path wantedFile;

    private String lastBody = "";
    private long lastWrite = 0;
    private int tickCounter = 0;
    private boolean failedOnce = false;

    private final Set<String> wanted = new HashSet<>();
    private long wantedStamp = Long.MIN_VALUE;
    private final IdentityHashMap<Block, String> names = new IdentityHashMap<>();

    @Override
    public void onInitializeClient() {
        String base = System.getenv("APPDATA");
        Path dir = (base != null && !base.isBlank())
                ? Path.of(base, "WrenchMacros")
                : Path.of(System.getProperty("user.home"), ".wrench-macros");
        stateFile = dir.resolve("mc_state.txt");
        stateTmp = dir.resolve("mc_state.tmp");
        blocksFile = dir.resolve("mc_blocks.txt");
        blocksTmp = dir.resolve("mc_blocks.tmp");
        wantedFile = dir.resolve("mc_wanted.txt");
        try {
            Files.createDirectories(dir);
        } catch (IOException e) {
            LOG.error("BlockProbe cannot create {}", dir, e);
            return;
        }
        ClientTickEvents.END_CLIENT_TICK.register(this::tick);
        LOG.info("BlockProbe writes to {}", dir);
    }

    private void tick(Minecraft mc) {
        long now = System.currentTimeMillis();
        String body = describe(mc);
        if (!body.equals(lastBody) || now - lastWrite >= HEARTBEAT_MS) {
            lastBody = body;
            lastWrite = now;
            write(stateTmp, stateFile, "v=1;t=" + now + ";" + body);
        }
        if (++tickCounter >= SCAN_EVERY_TICKS) {
            tickCounter = 0;
            scanAndWrite(mc, now);
        }
    }

    /** Everything after the timestamp of mc_state.txt. Equal text means "nothing changed". */
    private String describe(Minecraft mc) {
        LocalPlayer player = mc.player;
        ClientLevel level = mc.level;
        if (player == null || level == null) {
            return "state=idle";
        }
        Vec3 eye = player.getEyePosition();
        String view = String.format(Locale.ROOT, "yaw=%.2f;pitch=%.2f;ex=%.3f;ey=%.3f;ez=%.3f;fov=%d",
                player.getYRot(), player.getXRot(), eye.x, eye.y, eye.z, mc.options.fov().get());
        HitResult hit = player.pick(FAR_RANGE, 1.0F, false);
        if (!(hit instanceof BlockHitResult blockHit) || hit.getType() != HitResult.Type.BLOCK) {
            return "state=none;" + view;
        }
        BlockPos pos = blockHit.getBlockPos();
        BlockState state = level.getBlockState(pos);
        String id = BuiltInRegistries.BLOCK.getKey(state.getBlock()).toString();
        double dist = eye.distanceTo(blockHit.getLocation());
        double reach = player.blockInteractionRange();
        return String.format(Locale.ROOT,
                "state=block;id=%s;x=%d;y=%d;z=%d;dist=%.2f;reach=%.2f;inreach=%d;%s",
                id, pos.getX(), pos.getY(), pos.getZ(), dist, reach, dist <= reach ? 1 : 0, view);
    }

    // ---------------------------------------------------------------- block scan

    private void scanAndWrite(Minecraft mc, long now) {
        LocalPlayer player = mc.player;
        ClientLevel level = mc.level;
        if (player == null || level == null) {
            return;
        }
        reloadWanted();
        List<Row> rows = scan(level, player);
        StringBuilder sb = new StringBuilder(rows.size() * 40 + 64);
        sb.append("v=1;t=").append(now).append(";n=").append(rows.size()).append('\n');
        for (Row r : rows) {
            sb.append(r.kind()).append(',').append(r.x()).append(',').append(r.y()).append(',').append(r.z())
                    .append(',').append(String.format(Locale.ROOT, "%.2f", r.dist())).append(',').append(r.mask());
            if (r.kind() == 'G') {
                sb.append(String.format(Locale.ROOT, ",%.3f,%.3f,%.3f", r.ax(), r.ay(), r.az()));
            }
            sb.append('\n');
        }
        write(blocksTmp, blocksFile, sb.toString());
    }

    private List<Row> scan(ClientLevel level, LocalPlayer player) {
        Vec3 eye = player.getEyePosition();
        BlockPos base = player.blockPosition();
        BlockPos.MutableBlockPos p = new BlockPos.MutableBlockPos();
        BlockPos.MutableBlockPos q = new BlockPos.MutableBlockPos();
        List<Row> wantedRows = new ArrayList<>();
        List<Row> redRows = new ArrayList<>();
        Direction[] dirs = Direction.values();

        for (int dx = -RADIUS_H; dx <= RADIUS_H; dx++) {
            for (int dy = -RADIUS_V; dy <= RADIUS_V; dy++) {
                for (int dz = -RADIUS_H; dz <= RADIUS_H; dz++) {
                    p.set(base.getX() + dx, base.getY() + dy, base.getZ() + dz);
                    BlockState state = level.getBlockState(p);
                    if (state.isAir()) {
                        continue;
                    }
                    String name = nameOf(state.getBlock());
                    boolean isWanted = wanted.contains(name);
                    if (!isWanted && !name.equals("bedrock")) {
                        continue;
                    }
                    double cx = p.getX() + 0.5;
                    double cy = p.getY() + 0.5;
                    double cz = p.getZ() + 0.5;
                    double ex = eye.x - cx;
                    double ey = eye.y - cy;
                    double ez = eye.z - cz;
                    double dist = Math.sqrt(ex * ex + ey * ey + ez * ez);
                    if (!isWanted && dist > RED_RADIUS) {
                        continue;
                    }
                    // The free face that points most directly at the player, if any.
                    Direction best = null;
                    double bestDot = 0.0;
                    int mask = 0;
                    for (Direction dir : dirs) {
                        q.setWithOffset(p, dir);
                        if (!level.getBlockState(q).isAir()) {
                            continue;
                        }
                        mask |= 1 << faceBit(dir);
                        double dot = dir.getStepX() * ex + dir.getStepY() * ey + dir.getStepZ() * ez;
                        if (dot > bestDot) {
                            bestDot = dot;
                            best = dir;
                        }
                    }
                    int x = p.getX();
                    int y = p.getY();
                    int z = p.getZ();
                    if (isWanted && best != null) {
                        wantedRows.add(new Row('G', x, y, z, dist, mask,
                                cx + best.getStepX() * FACE_INSET,
                                cy + best.getStepY() * FACE_INSET,
                                cz + best.getStepZ() * FACE_INSET));
                    } else if (isWanted) {
                        wantedRows.add(new Row('Y', x, y, z, dist, 0, 0, 0, 0));
                    } else if (best != null) {
                        redRows.add(new Row('R', x, y, z, dist, mask, 0, 0, 0));
                    }
                }
            }
        }
        Comparator<Row> byDist = Comparator.comparingDouble(Row::dist);
        wantedRows.sort(byDist);
        redRows.sort(byDist);
        List<Row> out = new ArrayList<>(Math.min(wantedRows.size(), MAX_WANTED_ROWS) + Math.min(redRows.size(), MAX_RED_ROWS));
        out.addAll(wantedRows.subList(0, Math.min(wantedRows.size(), MAX_WANTED_ROWS)));
        out.addAll(redRows.subList(0, Math.min(redRows.size(), MAX_RED_ROWS)));
        out.sort(byDist);
        return out;
    }

    /** 0 is -x, 1 is +x, 2 is -y, 3 is +y, 4 is -z, 5 is +z. */
    private static int faceBit(Direction d) {
        if (d.getStepX() != 0) {
            return d.getStepX() > 0 ? 1 : 0;
        }
        if (d.getStepY() != 0) {
            return d.getStepY() > 0 ? 3 : 2;
        }
        return d.getStepZ() > 0 ? 5 : 4;
    }

    private String nameOf(Block block) {
        return names.computeIfAbsent(block, b -> BuiltInRegistries.BLOCK.getKey(b).getPath());
    }

    /** Re-reads mc_wanted.txt when its modification time changed. A missing file means nothing is mineable. */
    private void reloadWanted() {
        try {
            long stamp = Files.getLastModifiedTime(wantedFile).toMillis();
            if (stamp == wantedStamp) {
                return;
            }
            Set<String> next = new HashSet<>();
            for (String line : Files.readAllLines(wantedFile, StandardCharsets.UTF_8)) {
                String s = line.trim();
                if (s.startsWith("minecraft:")) {
                    s = s.substring("minecraft:".length());
                }
                if (!s.isEmpty()) {
                    next.add(s);
                }
            }
            wanted.clear();
            wanted.addAll(next);
            wantedStamp = stamp;
        } catch (IOException e) {
            wanted.clear();
            wantedStamp = Long.MIN_VALUE;
        }
    }

    /** Writes a temp file and renames it over the real one, so a reader never sees half a file. */
    private void write(Path tmp, Path target, String text) {
        try {
            Files.writeString(tmp, text, StandardCharsets.UTF_8);
            Files.move(tmp, target, StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE);
        } catch (IOException e) {
            if (!failedOnce) {
                failedOnce = true;
                LOG.warn("BlockProbe could not write {}: {}", target, e.toString());
            }
        }
    }
}
