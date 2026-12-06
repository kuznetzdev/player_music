package dev.kuznetz.neonmusic;

import android.app.Activity;
import android.app.Dialog;
import android.content.Context;
import android.content.res.ColorStateList;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.RippleDrawable;
import android.view.Gravity;
import android.view.Window;
import android.view.WindowManager;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

final class SceneOptions {
    private static final int TEXT = 0xfff0eef6;
    private static final int MUTED = 0xffb3abbe;
    private static final int ACCENT = 0xffdbff78;
    private static final int CARD = 0xff171722;
    private static final int BUTTON = 0xff222231;
    private static final int PICK = 0xff32382b;
    private static final String[] DETAILS = {
        "Спирали вращаются в такт", "Контуры меняются от частот",
        "Кольца уходят в глубину", "Переплетаются световые петли", "Частицы пульсируют на ударах"
    };
    private static final String[] LEVELS = {"Мягко", "Живо", "Acid"};

    static void show(PlayerActivity.Artwork view) {
        Context context = view.getContext();
        if (context instanceof Activity && (((Activity) context).isFinishing() || ((Activity) context).isDestroyed())) return;
        Dialog dialog = new Dialog(context);
        dialog.requestWindowFeature(Window.FEATURE_NO_TITLE);

        LinearLayout panel = column(context);
        panel.setPadding(dp(context, 16), dp(context, 14), dp(context, 16), dp(context, 14));
        panel.setBackground(shape(context, CARD, 22));

        TextView title = text(context, "Визуализация", 22, TEXT, true);
        if (android.os.Build.VERSION.SDK_INT >= 28) title.setAccessibilityHeading(true);
        panel.addView(title);

        LinearLayout items = column(context);
        ScrollView scroll = new ScrollView(context);
        scroll.setVerticalScrollBarEnabled(false);
        scroll.addView(items);
        panel.addView(scroll, new LinearLayout.LayoutParams(-1, -2));

        int[] chosen = {view.currentStyle(), view.currentIntensity()};
        TextView[] styleViews = new TextView[GlassScene.STYLES.length];
        TextView[] intensityViews = new TextView[LEVELS.length];
        Runnable refresh = () -> {
            for (int i = 0; i < styleViews.length; i++) selected(styleViews[i], i == chosen[0]);
            for (int i = 0; i < intensityViews.length; i++) selected(intensityViews[i], i == chosen[1]);
        };
        for (int i = 0; i < styleViews.length; i++) {
            final int index = i;
            TextView row = text(context, GlassScene.STYLES[i], 15, TEXT, true);
            row.setPadding(dp(context, 12), 0, dp(context, 12), 0);
            row.setGravity(Gravity.CENTER_VERTICAL);
            row.setContentDescription(GlassScene.STYLES[i] + ". " + DETAILS[i]);
            styleViews[i] = row;
            row.setOnClickListener(v -> { chosen[0] = index; refresh.run(); });
            add(items, row, 48, 5);
        }

        add(items, text(context, "Интенсивность", 14, MUTED, true), -2, 14);
        LinearLayout intensity = new LinearLayout(context);
        for (int i = 0; i < LEVELS.length; i++) {
            final int index = i;
            TextView cell = text(context, LEVELS[i], 14, TEXT, true);
            cell.setGravity(Gravity.CENTER);
            intensityViews[i] = cell;
            cell.setOnClickListener(v -> { chosen[1] = index; refresh.run(); });
            LinearLayout.LayoutParams slot = new LinearLayout.LayoutParams(0, -1, 1);
            if (i > 0) slot.setMarginStart(dp(context, 6));
            intensity.addView(cell, slot);
        }
        add(items, intensity, 48, 6);
        refresh.run();

        TextView done = text(context, "Применить", 15, 0xff171c0e, true);
        done.setGravity(Gravity.CENTER);
        ripple(done, ACCENT);
        done.setOnClickListener(v -> {
            view.applyScene(chosen[0], chosen[1]);
            dialog.dismiss();
        });
        add(panel, done, 48, 12);
        dialog.setContentView(panel);
        Window window = dialog.getWindow();
        if (window == null) return;
        window.setBackgroundDrawableResource(android.R.color.transparent);
        window.setGravity(Gravity.BOTTOM);
        window.addFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND);
        window.setDimAmount(.6f);
        int height = context.getResources().getConfiguration().screenHeightDp;
        if (height < 500) scroll.getLayoutParams().height = dp(context, Math.max(92, height - 140));
        dialog.show();
        int width = context.getResources().getConfiguration().screenWidthDp;
        window.setLayout(width > 520 ? dp(context, 520) : -1, -2);
    }

    private static void selected(TextView view, boolean selected) {
        ripple(view, selected ? PICK : BUTTON);
        view.setSelected(selected);
        view.setTextColor(selected ? ACCENT : TEXT);
    }

    private static void ripple(TextView view, int color) {
        Context context = view.getContext();
        view.setBackground(new RippleDrawable(ColorStateList.valueOf(0x26ffffff), shape(context, color, 11), null));
        view.setFocusable(true);
    }

    private static LinearLayout column(Context context) {
        LinearLayout group = new LinearLayout(context);
        group.setOrientation(LinearLayout.VERTICAL);
        return group;
    }

    private static TextView text(Context context, String label, int size, int color, boolean bold) {
        TextView view = new TextView(context);
        view.setText(label);
        view.setTextSize(size);
        view.setTextColor(color);
        if (bold) view.setTypeface(Typeface.DEFAULT_BOLD);
        return view;
    }

    private static GradientDrawable shape(Context context, int color, int radius) {
        GradientDrawable drawable = new GradientDrawable();
        drawable.setColor(color);
        drawable.setCornerRadius(dp(context, radius));
        return drawable;
    }

    private static void add(LinearLayout parent, android.view.View view, int height, int gap) {
        Context context = parent.getContext();
        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(-1, height < 0 ? height : dp(context, height));
        params.topMargin = dp(context, gap);
        parent.addView(view, params);
    }

    private static int dp(Context context, int size) {
        return Math.round(size * context.getResources().getDisplayMetrics().density);
    }
}
