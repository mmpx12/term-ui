package ohi.andre.consolelauncher.managers;

import android.content.Context;

import java.io.BufferedReader;
import java.io.BufferedWriter;
import java.io.File;
import java.io.FileReader;
import java.io.FileWriter;
import java.io.IOException;
import java.util.ArrayList;
import java.util.List;

import ohi.andre.consolelauncher.tuils.Tuils;

/**
 * Newest unlock first. The status line shows the latest few; this file keeps 50.
 */
public final class UnlockLog {

    public static final int MAX_STORED = 50;
    public static final String FILE_NAME = "unlocks.txt";

    private UnlockLog() {}

    public static File file() {
        File folder = Tuils.getFolder();
        if (folder == null) return null;
        return new File(folder, FILE_NAME);
    }

    public static synchronized List<Long> read() {
        List<Long> times = new ArrayList<>();
        File file = file();
        if (file == null || !file.isFile()) return times;

        BufferedReader reader = null;
        try {
            reader = new BufferedReader(new FileReader(file));
            String line;
            while ((line = reader.readLine()) != null && times.size() < MAX_STORED) {
                line = line.trim();
                if (line.length() == 0) continue;
                try {
                    times.add(Long.parseLong(line));
                } catch (NumberFormatException ignored) {}
            }
        } catch (IOException ignored) {
        } finally {
            try {
                if (reader != null) reader.close();
            } catch (IOException ignored) {}
        }
        return times;
    }

    public static synchronized void add(long time) {
        List<Long> times = read();
        times.add(0, time);
        while (times.size() > MAX_STORED) times.remove(times.size() - 1);
        write(times);
    }

    public static String format(Context context, int limit) {
        List<Long> times = read();
        if (times.isEmpty()) return "No unlocks recorded";

        int count = limit <= 0 ? times.size() : Math.min(limit, times.size());
        StringBuilder builder = new StringBuilder();
        for (int i = 0; i < count; i++) {
            if (i > 0) builder.append('\n');
            CharSequence when = TimeManager.instance == null
                    ? String.valueOf(times.get(i))
                    : TimeManager.instance.getCharSequence("%t", times.get(i));
            builder.append(i + 1).append("  ").append(when);
        }
        return builder.toString();
    }

    private static void write(List<Long> times) {
        File file = file();
        if (file == null) return;
        File folder = file.getParentFile();
        if (folder != null && !folder.exists() && !folder.mkdirs()) return;

        BufferedWriter writer = null;
        try {
            writer = new BufferedWriter(new FileWriter(file, false));
            for (Long time : times) {
                writer.write(Long.toString(time));
                writer.newLine();
            }
        } catch (IOException ignored) {
        } finally {
            try {
                if (writer != null) writer.close();
            } catch (IOException ignored) {}
        }
    }
}
