package dev.kuznetz.neonmusic;

/* loaded from: classes.dex */
final class PlayerLayout {
    final int artHeight;
    final boolean compact;
    final int maxWidth = 1100;
    final int padding;
    final boolean split;

    PlayerLayout(int i, int i2) {
        int i3 = i < 360 ? 14 : i >= 820 ? 24 : 18;
        this.padding = i3;
        boolean z = i >= 560 && (i > i2 || i >= 820);
        this.split = z;
        boolean z2 = !z && i2 < 650;
        this.compact = z2;
        int min = Math.min(i, 1100) - (i3 * 2);
        if (z) {
            this.artHeight = Math.max(218, Math.min(520, Math.min(i2 - 104, (int) ((min - 18) * 0.54f))));
        } else {
            this.artHeight = Math.max(z2 ? 198 : 226, Math.min(410, Math.min(min + 18, i2 - (z2 ? 355 : 315))));
        }
    }
}
