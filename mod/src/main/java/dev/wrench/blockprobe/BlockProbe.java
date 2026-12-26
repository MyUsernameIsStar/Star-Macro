package dev.wrench.blockprobe;

import com.mojang.logging.LogUtils;
import net.fabricmc.api.ClientModInitializer;
import net.fabricmc.fabric.api.client.event.lifecycle.v1.ClientTickEvents;
import net.fabricmc.fabric.api.client.rendering.v1.level.LevelRenderContext;
import net.fabricmc.fabric.api.client.rendering.v1.level.LevelRenderEvents;
import net.minecraft.client.Minecraft;
import net.minecraft.client.multiplayer.ClientLevel;
import net.minecraft.client.player.LocalPlayer;
import net.minecraft.core.BlockPos;
import net.minecraft.core.Direction;
import net.minecraft.core.registries.BuiltInRegistries;
import net.minecraft.gizmos.GizmoStyle;
import net.minecraft.gizmos.Gizmos;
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
 *
 * It also draws the overlay in the game itself (vanilla gizmos, drawn in LevelRenderEvents.BEFORE_GIZMOS): mineable
 * blocks get a translucent green fill, bedrock a red one, both with a blue outline, plus a green line from the
 * crosshair to the block the macro goes to next. The macro controls it through mc_overlay.txt: "on=1" or "on=0", and
 * "next=x,y,z" (or "next=" for none). Without that file the overlay is on and has no line. Drawing only reads data.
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
    private Path overlayFile;
    private Path particlesFile;
    private Path particlesTmp;
    private Path particleTypesFile;
    private Path particleTypesTmp;

    private String lastBody = "";
    private long lastWrite = 0;
    private int tickCounter = 0;
    private boolean failedOnce = false;

    private final Set<String> wanted = new HashSet<>();
    private long wantedStamp = Long.MIN_VALUE;
    private final IdentityHashMap<Block, String> names = new IdentityHashMap<>();

    // Overlay state. rows is replaced as a whole by the tick thread, which is also the render thread in the client.
    private static final int COLOR_GREEN_FILL = 0x5500E060;
    private static final int COLOR_RED_FILL = 0x55FF3030;
    private static final int COLOR_EDGE = 0xFF285AFF;
    private static final int COLOR_LINE = 0xFF00E060;
    private static final float EDGE_WIDTH = 2.0F;
    private static final float LINE_WIDTH = 3.0F;
    private static final int MAX_DRAWN_ROWS = 220;
    private static final String PARTICLE_TARGET_TYPE = "minecraft:crit";
    private static final long PARTICLE_SHOWN_MS = 1500;
    private static final int COLOR_PARTICLE = 0xFFFF2BFF;
    private static final float PARTICLE_DOT_SIZE = 9.0F;
    private volatile List<Row> drawRows = List.of();
    private volatile boolean overlayOn = true;
    private volatile BlockPos nextTarget = null;
    private long overlayStamp = Long.MIN_VALUE;
    private boolean drawFailedOnce = false;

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
        overlayFile = dir.resolve("mc_overlay.txt");
        particlesFile = dir.resolve("mc_particles.txt");
        particlesTmp = dir.resolve("mc_particles.tmp");
        particleTypesFile = dir.resolve("mc_particle_types.txt");
        particleTypesTmp = dir.resolve("mc_particle_types.tmp");
        try {
            Files.createDirectories(dir);
        } catch (IOException e) {
            LOG.error("BlockProbe cannot create {}", dir, e);
            return;
        }
        ClientTickEvents.END_CLIENT_TICK.register(this::tick);
        LevelRenderEvents.BEFORE_GIZMOS.register(this::drawOverlay);
        // a target particle is written to mc_particles.txt the moment its packet arrives, not at the next tick
        ParticleLog.onTargetParticle = () -> writeParticles(System.currentTimeMillis(), true);
        LOG.info("BlockProbe writes to {}", dir);
    }

    private void tick(Minecraft mc) {
        long now = System.currentTimeMillis();
        reloadOverlay();
        String body = describe(mc);
        if (!body.equals(lastBody) || now - lastWrite >= HEARTBEAT_MS) {
            lastBody = body;
            lastWrite = now;
            write(stateTmp, stateFile, "v=1;t=" + now + ";" + body);
        }
        writeParticles(now, false);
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
        List<Row> shown = new ArrayList<>();
        for (Row r : rows) {
            if ((r.kind() == 'G' || r.kind() == 'R') && shown.size() < MAX_DRAWN_ROWS) {
                shown.add(r);
            }
        }
        drawRows = shown;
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

    // ---------------------------------------------------------------- particles

    private static final long PARTICLE_KEEP_MS = 4000;
    private String lastParticleBody = "";
    private long lastParticleWrite = 0;
    private int particleTypesTicks = 0;

    /**
     * mc_particles.txt: "v=1;t=..;n=.." then one row per recent particle packet:
     * type,color,x,y,z,count,ageMs,bx,by,bz,status. The last four say which block a target particle belongs to (the
     * solid block whose cube is nearest to it, within 0.35) and its status now: M mineable (in mc_wanted.txt),
     * B bedrock, X some other block, A no block found; "0,0,0,-" for particles of other types.
     * mc_particle_types.txt: a running tally per type and color since the game started (to see what an effect is).
     */
    private void writeParticles(long now, boolean force) {
        List<ParticleLog.Entry> recent = ParticleLog.recent(now, PARTICLE_KEEP_MS);
        StringBuilder sb = new StringBuilder(recent.size() * 60 + 48);
        ClientLevel level = Minecraft.getInstance().level;
        for (ParticleLog.Entry e : recent) {
            // the block the particle belongs to and its status right now, so a block that was just mined (bedrock) is
            // known as not mineable even while its particle is still around
            String blockInfo = e.type().equals(PARTICLE_TARGET_TYPE) && level != null
                    ? particleBlock(level, e.x(), e.y(), e.z()) : "0,0,0,-";
            sb.append(e.type()).append(',').append(e.color())
                    .append(String.format(Locale.ROOT, ",%.3f,%.3f,%.3f,%d,%d,%s\n",
                            e.x(), e.y(), e.z(), e.count(), now - e.time(), blockInfo));
        }
        String rows = sb.toString();
        // the ages change every tick, so rewrite when the set changed or every 100 ms
        if (!rows.isEmpty() || !lastParticleBody.isEmpty()) {
            if (force || now - lastParticleWrite >= 100) {
                lastParticleWrite = now;
                lastParticleBody = rows;
                write(particlesTmp, particlesFile, "v=1;t=" + now + ";n=" + recent.size() + "\n" + rows);
            }
        }
        if (++particleTypesTicks >= 20) {
            particleTypesTicks = 0;
            String tally = ParticleLog.tallyTextIfChanged();
            if (tally != null) {
                write(particleTypesTmp, particleTypesFile, tally);
            }
        }
    }

    private String particleBlock(ClientLevel level, double px, double py, double pz) {
        int fx = (int) Math.floor(px);
        int fy = (int) Math.floor(py);
        int fz = (int) Math.floor(pz);
        double best = Double.MAX_VALUE;
        BlockPos bestPos = null;
        BlockState bestState = null;
        for (int dx = -1; dx <= 1; dx++) {
            for (int dy = -1; dy <= 1; dy++) {
                for (int dz = -1; dz <= 1; dz++) {
                    BlockPos p = new BlockPos(fx + dx, fy + dy, fz + dz);
                    BlockState st = level.getBlockState(p);
                    if (st.isAir()) {
                        continue;
                    }
                    double ex = Math.max(Math.max(p.getX() - px, 0.0), px - (p.getX() + 1));
                    double ey = Math.max(Math.max(p.getY() - py, 0.0), py - (p.getY() + 1));
                    double ez = Math.max(Math.max(p.getZ() - pz, 0.0), pz - (p.getZ() + 1));
                    double d = Math.sqrt(ex * ex + ey * ey + ez * ez);
                    if (d < best) {
                        best = d;
                        bestPos = p;
                        bestState = st;
                    }
                }
            }
        }
        if (bestPos == null || best > 0.35) {
            return "0,0,0,A";
        }
        String name = nameOf(bestState.getBlock());
        char status = wanted.contains(name) ? 'M' : name.equals("bedrock") ? 'B' : 'X';
        return bestPos.getX() + "," + bestPos.getY() + "," + bestPos.getZ() + "," + status;
    }

    // ---------------------------------------------------------------- overlay

    private void drawOverlay(LevelRenderContext context) {
        if (!overlayOn) {
            return;
        }
        Minecraft mc = Minecraft.getInstance();
        LocalPlayer player = mc.player;
        if (player == null || mc.level == null) {
            return;
        }
        try {
            GizmoStyle green = GizmoStyle.strokeAndFill(COLOR_EDGE, EDGE_WIDTH, COLOR_GREEN_FILL);
            GizmoStyle red = GizmoStyle.strokeAndFill(COLOR_EDGE, EDGE_WIDTH, COLOR_RED_FILL);
            for (Row r : drawRows) {
                Gizmos.cuboid(new BlockPos(r.x(), r.y(), r.z()), r.kind() == 'G' ? green : red);
            }
            // Where the mod thinks the Precision Mining target is: a magenta dot on every crit particle of the last 1.5 s.
            long nowMs = System.currentTimeMillis();
            for (ParticleLog.Entry e : ParticleLog.recent(nowMs, PARTICLE_SHOWN_MS)) {
                if (e.type().equals(PARTICLE_TARGET_TYPE)) {
                    Gizmos.point(new Vec3(e.x(), e.y(), e.z()), COLOR_PARTICLE, PARTICLE_DOT_SIZE).setAlwaysOnTop();
                }
            }
            BlockPos next = nextTarget;
            if (next != null) {
                Vec3 eye = player.getEyePosition();
                Vec3 look = player.getLookAngle();
                Vec3 from = eye.add(look.scale(1.2)).add(0.0, -0.12, 0.0);
                Vec3 to = new Vec3(next.getX() + 0.5, next.getY() + 0.5, next.getZ() + 0.5);
                Gizmos.line(from, to, COLOR_LINE, LINE_WIDTH).setAlwaysOnTop();
            }
        } catch (RuntimeException e) {
            if (!drawFailedOnce) {
                drawFailedOnce = true;
                LOG.warn("BlockProbe overlay could not draw: {}", e.toString());
            }
        }
    }

    /** Re-reads mc_overlay.txt when its modification time changed. A missing file means: on, no line. */
    private void reloadOverlay() {
        try {
            long stamp = Files.getLastModifiedTime(overlayFile).toMillis();
            if (stamp == overlayStamp) {
                return;
            }
            boolean on = true;
            BlockPos next = null;
            for (String line : Files.readAllLines(overlayFile, StandardCharsets.UTF_8)) {
                String s = line.trim();
                if (s.startsWith("on=")) {
                    on = !s.substring(3).trim().equals("0");
                } else if (s.startsWith("next=")) {
                    String[] parts = s.substring(5).trim().split(",");
                    if (parts.length == 3) {
                        try {
                            next = new BlockPos(Integer.parseInt(parts[0].trim()),
                                    Integer.parseInt(parts[1].trim()), Integer.parseInt(parts[2].trim()));
                        } catch (NumberFormatException ignored) {
                            next = null;
                        }
                    }
                }
            }
            overlayOn = on;
            nextTarget = next;
            overlayStamp = stamp;
        } catch (IOException e) {
            overlayOn = true;
            nextTarget = null;
            overlayStamp = Long.MIN_VALUE;
        }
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
