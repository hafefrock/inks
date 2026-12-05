/*
 * Perekam crash sederhana untuk build Android eksperimen.
 *
 * Saat aplikasi dibuka, kelas ini memeriksa apakah proses sebelumnya berhenti
 * karena crash (ApplicationExitInfo, Android 11+). Jika ya, ia menulis laporan
 * ke folder Download: alasan keluar, info perangkat, log aplikasi sendiri
 * (logcat milik UID aplikasi), dan tombstone crash native (Android 12+).
 *
 * Disalin ke gdk/android/glue/java/org/gtk/android/ oleh android/ci/build-gtk-demo.sh
 * dan dipanggil dari RuntimeApplication.onCreate().
 *
 * SPDX-License-Identifier: LGPL-2.1-or-later
 */

package org.gtk.android;

import android.app.ActivityManager;
import android.app.ApplicationExitInfo;
import android.content.ContentValues;
import android.content.Context;
import android.content.SharedPreferences;
import android.net.Uri;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.provider.MediaStore;
import android.util.Base64;
import android.util.Log;
import android.widget.Toast;

import java.io.BufferedReader;
import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.text.SimpleDateFormat;
import java.util.ArrayDeque;
import java.util.Date;
import java.util.List;
import java.util.Locale;

public final class CrashReporter {
	private static final String TAG = "CrashReporter";
	private static final String PREFS = "crash_reporter";
	private static final String KEY_LAST = "last_timestamp";
	private static final int MAX_LOG_LINES = 4000;
	private static final int MAX_TRACE_BYTES = 4 * 1024 * 1024;

	private CrashReporter() {}

	public static void collect(final Context context) {
		final Context app = context.getApplicationContext() != null ? context.getApplicationContext() : context;
		// Dikerjakan di thread terpisah supaya tidak menahan startup aplikasi.
		new Thread(new Runnable() {
			@Override
			public void run() {
				try {
					collectBlocking(app);
				} catch (Throwable t) {
					Log.w(TAG, "Gagal membuat laporan crash", t);
				}
			}
		}, "CrashReporter").start();
	}

	private static void collectBlocking(Context context) throws Exception {
		ActivityManager am = (ActivityManager) context.getSystemService(Context.ACTIVITY_SERVICE);
		if (am == null)
			return;
		List<ApplicationExitInfo> exits = am.getHistoricalProcessExitReasons(context.getPackageName(), 0, 5);
		if (exits == null || exits.isEmpty())
			return;

		SharedPreferences prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
		long last = prefs.getLong(KEY_LAST, 0);

		ApplicationExitInfo crash = null;
		for (ApplicationExitInfo info : exits) {
			if (info.getTimestamp() <= last)
				continue;
			int r = info.getReason();
			if (r == ApplicationExitInfo.REASON_CRASH
					|| r == ApplicationExitInfo.REASON_CRASH_NATIVE
					|| r == ApplicationExitInfo.REASON_ANR
					|| r == ApplicationExitInfo.REASON_SIGNALED
					|| r == ApplicationExitInfo.REASON_INITIALIZATION_FAILURE) {
				crash = info; // daftar terurut dari yang terbaru
				break;
			}
		}
		// Tandai semua yang sudah dilihat, supaya crash yang sama tidak dilaporkan dua kali.
		prefs.edit().putLong(KEY_LAST, exits.get(0).getTimestamp()).apply();
		if (crash == null)
			return;

		StringBuilder sb = new StringBuilder();
		SimpleDateFormat fmt = new SimpleDateFormat("yyyy-MM-dd HH:mm:ss Z", Locale.US);
		sb.append("=== Laporan crash ===\n");
		sb.append("paket: ").append(context.getPackageName()).append('\n');
		try {
			sb.append("versi: ").append(context.getPackageManager()
					.getPackageInfo(context.getPackageName(), 0).versionName).append('\n');
		} catch (Exception ignored) {
		}
		sb.append("waktu crash: ").append(fmt.format(new Date(crash.getTimestamp()))).append('\n');
		sb.append("alasan: ").append(reasonName(crash.getReason())).append(" (").append(crash.getReason()).append(")\n");
		sb.append("status: ").append(crash.getStatus()).append('\n');
		sb.append("deskripsi: ").append(crash.getDescription()).append('\n');
		sb.append("pss/rss KB: ").append(crash.getPss()).append(" / ").append(crash.getRss()).append('\n');
		sb.append("\n=== Perangkat ===\n");
		sb.append("model: ").append(Build.MANUFACTURER).append(' ').append(Build.MODEL).append('\n');
		sb.append("android: ").append(Build.VERSION.RELEASE).append(" (SDK ").append(Build.VERSION.SDK_INT).append(")\n");
		sb.append("abi: ").append(String.join(",", Build.SUPPORTED_ABIS)).append('\n');
		sb.append("hardware: ").append(Build.HARDWARE).append(" / ").append(Build.BOARD).append('\n');

		sb.append("\n=== Semua alasan keluar terakhir ===\n");
		for (ApplicationExitInfo info : exits) {
			sb.append(fmt.format(new Date(info.getTimestamp()))).append("  ")
					.append(reasonName(info.getReason())).append("  ")
					.append(info.getDescription()).append('\n');
		}

		byte[] trace = null;
		try (InputStream in = crash.getTraceInputStream()) {
			if (in != null)
				trace = readAll(in, MAX_TRACE_BYTES);
		} catch (Exception e) {
			sb.append("\n(gagal membaca trace: ").append(e).append(")\n");
		}

		sb.append("\n=== Log aplikasi (logcat) ===\n");
		sb.append(readLogcat());

		if (trace != null) {
			if (crash.getReason() == ApplicationExitInfo.REASON_CRASH_NATIVE) {
				sb.append("\n=== Tombstone (teks yang terbaca) ===\n");
				sb.append(printableStrings(trace));
				sb.append("\n=== Tombstone (protobuf, base64) ===\n");
				sb.append(Base64.encodeToString(trace, Base64.DEFAULT));
			} else {
				sb.append("\n=== Trace ===\n");
				sb.append(new String(trace, StandardCharsets.UTF_8));
			}
		}

		String name = "gtk-crash-" + new SimpleDateFormat("yyyyMMdd-HHmmss", Locale.US)
				.format(new Date(crash.getTimestamp())) + ".txt";
		final String saved = writeToDownloads(context, name, sb.toString());
		final Context ctx = context;
		new Handler(Looper.getMainLooper()).post(new Runnable() {
			@Override
			public void run() {
				Toast.makeText(ctx,
						saved != null ? "Log crash disimpan di Download/" + saved : "Gagal menyimpan log crash",
						Toast.LENGTH_LONG).show();
			}
		});
	}

	private static String readLogcat() {
		try {
			Process p = Runtime.getRuntime().exec(new String[] {
					"logcat", "-d", "-v", "threadtime"
			});
			ArrayDeque<String> lines = new ArrayDeque<>();
			try (BufferedReader r = new BufferedReader(new InputStreamReader(p.getInputStream(), StandardCharsets.UTF_8))) {
				String line;
				while ((line = r.readLine()) != null) {
					lines.addLast(line);
					if (lines.size() > MAX_LOG_LINES)
						lines.removeFirst();
				}
			}
			p.waitFor();
			StringBuilder sb = new StringBuilder();
			for (String l : lines)
				sb.append(l).append('\n');
			return sb.toString();
		} catch (Exception e) {
			return "(gagal membaca logcat: " + e + ")\n";
		}
	}

	private static byte[] readAll(InputStream in, int max) throws Exception {
		ByteArrayOutputStream out = new ByteArrayOutputStream();
		byte[] buf = new byte[16384];
		int n;
		while ((n = in.read(buf)) > 0 && out.size() < max)
			out.write(buf, 0, n);
		return out.toByteArray();
	}

	/* Seperti perintah `strings`: ambil potongan teks dari tombstone protobuf. */
	private static String printableStrings(byte[] data) {
		StringBuilder out = new StringBuilder();
		StringBuilder cur = new StringBuilder();
		for (byte b : data) {
			int c = b & 0xff;
			if (c >= 0x20 && c < 0x7f) {
				cur.append((char) c);
			} else {
				if (cur.length() >= 4)
					out.append(cur).append('\n');
				cur.setLength(0);
			}
		}
		if (cur.length() >= 4)
			out.append(cur).append('\n');
		return out.toString();
	}

	private static String writeToDownloads(Context context, String name, String text) {
		try {
			ContentValues v = new ContentValues();
			v.put(MediaStore.Downloads.DISPLAY_NAME, name);
			v.put(MediaStore.Downloads.MIME_TYPE, "text/plain");
			Uri uri = context.getContentResolver().insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, v);
			if (uri == null)
				return null;
			try (OutputStream os = context.getContentResolver().openOutputStream(uri)) {
				if (os == null)
					return null;
				os.write(text.getBytes(StandardCharsets.UTF_8));
			}
			return name;
		} catch (Exception e) {
			Log.w(TAG, "Gagal menulis ke Download", e);
			return null;
		}
	}

	private static String reasonName(int reason) {
		switch (reason) {
			case ApplicationExitInfo.REASON_ANR: return "ANR";
			case ApplicationExitInfo.REASON_CRASH: return "CRASH (Java)";
			case ApplicationExitInfo.REASON_CRASH_NATIVE: return "CRASH_NATIVE";
			case ApplicationExitInfo.REASON_DEPENDENCY_DIED: return "DEPENDENCY_DIED";
			case ApplicationExitInfo.REASON_EXCESSIVE_RESOURCE_USAGE: return "EXCESSIVE_RESOURCE_USAGE";
			case ApplicationExitInfo.REASON_EXIT_SELF: return "EXIT_SELF";
			case ApplicationExitInfo.REASON_INITIALIZATION_FAILURE: return "INITIALIZATION_FAILURE";
			case ApplicationExitInfo.REASON_LOW_MEMORY: return "LOW_MEMORY";
			case ApplicationExitInfo.REASON_OTHER: return "OTHER";
			case ApplicationExitInfo.REASON_PERMISSION_CHANGE: return "PERMISSION_CHANGE";
			case ApplicationExitInfo.REASON_SIGNALED: return "SIGNALED";
			case ApplicationExitInfo.REASON_USER_REQUESTED: return "USER_REQUESTED";
			case ApplicationExitInfo.REASON_USER_STOPPED: return "USER_STOPPED";
			default: return "UNKNOWN";
		}
	}
}
