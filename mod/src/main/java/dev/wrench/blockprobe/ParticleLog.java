package dev.wrench.blockprobe;

import net.minecraft.core.particles.ColorParticleOption;
import net.minecraft.core.particles.ParticleOptions;
import net.minecraft.core.registries.BuiltInRegistries;
import net.minecraft.network.protocol.game.ClientboundLevelParticlesPacket;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/**
 * Remembers the particles the server sends (ClientboundLevelParticlesPacket), read-only: type, color (only for
 * particles that carry one), position, count and arrival time. Recent ones go to mc_particles.txt, and a running
 * tally per type and color goes to mc_particle_types.txt so it can be seen which type a particle effect uses.
 */
public final class ParticleLog {
    public record Entry(String type, String color, double x, double y, double z, int count, long time) {}

    public static final class Tally {
        public long seen;
        public double lastX;
        public double lastY;
        public double lastZ;
    }

    private static final int MAX_ENTRIES = 600;
    private static final Object LOCK = new Object();
    private static final List<Entry> RECENT = new ArrayList<>();
    private static final Map<String, Tally> TALLY = new LinkedHashMap<>();
    private static volatile boolean tallyChanged = false;
    /** Called right after a Precision Mining particle (target or hit) arrives, so the file can be written at once. */
    public static volatile Runnable onTargetParticle = null;

    private ParticleLog() {}

    public static void record(ClientboundLevelParticlesPacket packet) {
        ParticleOptions options = packet.getParticle();
        if (options == null) {
            return;
        }
        String type = String.valueOf(BuiltInRegistries.PARTICLE_TYPE.getKey(options.getType()));
        String color = "-";
        if (options instanceof ColorParticleOption c) {
            color = String.format(Locale.ROOT, "%02x%02x%02x",
                    Math.round(c.getRed() * 255), Math.round(c.getGreen() * 255), Math.round(c.getBlue() * 255));
        }
        long now = System.currentTimeMillis();
        Entry e = new Entry(type, color, packet.getX(), packet.getY(), packet.getZ(), packet.getCount(), now);
        synchronized (LOCK) {
            RECENT.add(e);
            if (RECENT.size() > MAX_ENTRIES) {
                RECENT.subList(0, RECENT.size() - MAX_ENTRIES).clear();
            }
            Tally t = TALLY.computeIfAbsent(type + " " + color, k -> new Tally());
            t.seen++;
            t.lastX = e.x();
            t.lastY = e.y();
            t.lastZ = e.z();
            tallyChanged = true;
        }
        Runnable hook = onTargetParticle;
        if (hook != null && (type.equals("minecraft:crit") || type.equals("minecraft:happy_villager"))) {
            hook.run();
        }
    }

    /** Entries newer than maxAgeMs, oldest first. */
    public static List<Entry> recent(long now, long maxAgeMs) {
        List<Entry> out = new ArrayList<>();
        synchronized (LOCK) {
            for (Entry e : RECENT) {
                if (now - e.time() <= maxAgeMs) {
                    out.add(e);
                }
            }
        }
        return out;
    }

    /** The tally as text, or null when nothing changed since the last call. */
    public static String tallyTextIfChanged() {
        synchronized (LOCK) {
            if (!tallyChanged) {
                return null;
            }
            tallyChanged = false;
            StringBuilder sb = new StringBuilder("v=1;types=").append(TALLY.size()).append('\n');
            for (Map.Entry<String, Tally> en : TALLY.entrySet()) {
                Tally t = en.getValue();
                sb.append(en.getKey()).append(" seen=").append(t.seen)
                        .append(String.format(Locale.ROOT, " last=%.2f,%.2f,%.2f", t.lastX, t.lastY, t.lastZ)).append('\n');
            }
            return sb.toString();
        }
    }
}
