package com.sspaste.client;

import com.google.gson.Gson;
import com.google.gson.GsonBuilder;
import com.sspaste.platform.PlatformHolder;
import com.google.gson.reflect.TypeToken;
import java.io.IOException;
import java.lang.reflect.Type;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.LocalDateTime;
import java.time.format.DateTimeFormatter;
import java.util.ArrayList;
import java.util.List;

public final class SSPasteHistory {
	private static final Gson GSON = new GsonBuilder().setPrettyPrinting().create();
	private static final Type LIST_TYPE = new TypeToken<List<Entry>>() {
	}.getType();
	private static Path configDir() {
		return PlatformHolder.get().configDir();
	}

	private static Path jsonPath0() {
		return configDir().resolve("sspaste-history.json");
	}

	private static Path htmlPath0() {
		return configDir().resolve("sspaste-history.html");
	}
	private static final int MAX_ENTRIES = 200;
	private static final DateTimeFormatter TIME_FORMAT = DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm:ss");
	private static final List<Entry> ENTRIES = new ArrayList<>();

	public record Entry(String time, String host, String url, String deleteUrl, String deleteKey) {
	}

	private SSPasteHistory() {
	}

	public static Path htmlPath() {
		return htmlPath0();
	}

	public static Path jsonPath() {
		return jsonPath0();
	}

	public static List<Entry> entries() {
		synchronized (ENTRIES) {
			return new ArrayList<>(ENTRIES);
		}
	}

	public static void load() {
		if (!Files.exists(jsonPath0())) {
			Path source = firstExisting("ssclip-history.json", "picpaste-history.json");
			if (source != null) {
				try {
					Files.copy(source, jsonPath0());
				} catch (IOException e) {
					SSPasteClient.LOGGER.warn("Could not migrate {}", source, e);
				}
			}
		}

		boolean failed = false;
		synchronized (ENTRIES) {
			ENTRIES.clear();
			if (Files.exists(jsonPath0())) {
				try {
					List<Entry> loaded = GSON.fromJson(
							Files.readString(jsonPath0(), StandardCharsets.UTF_8), LIST_TYPE);
					if (loaded != null) {
						ENTRIES.addAll(loaded);
					}
				} catch (Exception e) {
					failed = true;
					SSPasteClient.LOGGER.warn("Could not read {}", jsonPath0(), e);
					try {
						Files.copy(jsonPath0(), configDir().resolve("sspaste-history.json.bak"));
					} catch (IOException ignored) {
					}
				}
			}
			if (ENTRIES.size() > MAX_ENTRIES) {
				ENTRIES.subList(MAX_ENTRIES, ENTRIES.size()).clear();
			}
		}
		if (!failed) {
			save();
		}
	}

	public static void add(UploadResult result) {
		if (result == null || result.url() == null || result.url().isBlank()) {
			return;
		}
		Entry entry = new Entry(
				LocalDateTime.now().format(TIME_FORMAT),
				result.host(),
				result.url(),
				result.deleteUrl(),
				result.deleteKey());
		synchronized (ENTRIES) {
			ENTRIES.add(0, entry);
			while (ENTRIES.size() > MAX_ENTRIES) {
				ENTRIES.remove(ENTRIES.size() - 1);
			}
		}
		save();
	}

	public static void save() {
		List<Entry> copy;
		synchronized (ENTRIES) {
			copy = new ArrayList<>(ENTRIES);
		}
		try {
			Files.createDirectories(configDir());
			Files.writeString(jsonPath0(), GSON.toJson(copy) + System.lineSeparator(), StandardCharsets.UTF_8);
			Files.writeString(htmlPath0(), buildHtml(copy), StandardCharsets.UTF_8);
		} catch (IOException e) {
			SSPasteClient.LOGGER.warn("Could not write upload history", e);
		}
	}

	private record Texts(
			String lang,
			String title,
			String warn,
			String stored,
			String empty,
			String time,
			String host,
			String imageUrl,
			String delete,
			String openInGyazo,
			String deleteOnGyazo,
			String key,
			String noDeleteLink) {
	}

	private static final Texts TEXTS_EN = new Texts(
			"en",
			"SS Paste upload history",
			"Delete links are secrets. Do not share this file or <code>sspaste-history.json</code> with anyone.",
			"Showing the newest %d entries. JSON: <code>%s</code>",
			"No uploads yet.",
			"Time",
			"Host",
			"Image URL",
			"Delete",
			"Open in Gyazo",
			"Delete from the Gyazo page.",
			"Key: <code>%s</code>",
			"No delete link");

	private static final Texts TEXTS_JA = new Texts(
			"ja",
			"SS Paste アップロード履歴",
			"削除リンクは秘密情報です。このファイルや <code>sspaste-history.json</code> を他人と共有しないでください。",
			"新しい順に最大 %d 件を保存しています。JSON: <code>%s</code>",
			"まだアップロード履歴がありません。",
			"日時",
			"ホスト",
			"画像URL",
			"削除",
			"Gyazoで開く",
			"削除はGyazoの画面から行ってください。",
			"キー: <code>%s</code>",
			"削除リンクなし");

	private static Texts texts() {
		String code;
		try {
			code = net.minecraft.client.Minecraft.getInstance().options.languageCode;
		} catch (RuntimeException e) {
			code = null;
		}
		return code != null && code.startsWith("ja") ? TEXTS_JA : TEXTS_EN;
	}

	private static Path firstExisting(String... names) {
		for (String name : names) {
			Path candidate = configDir().resolve(name);
			if (Files.exists(candidate)) {
				return candidate;
			}
		}
		return null;
	}

	private static String buildHtml(List<Entry> entries) {
		Texts t = texts();
		StringBuilder html = new StringBuilder();
		html.append("<!doctype html>\n<html lang=\"").append(t.lang()).append("\">\n<head>\n<meta charset=\"utf-8\">\n");
		html.append("<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">\n");
		html.append("<title>").append(escape(t.title())).append("</title>\n");
		html.append("<style>\n");
		html.append(":root{color-scheme:light;--bg:#f7f7f8;--fg:#1a1a1a;--muted:#666;--line:#d0d0d5;--accent:#1e88e5;--danger:#c62828;}\n");
		html.append("body{margin:0;background:var(--bg);color:var(--fg);font-family:system-ui,-apple-system,'Segoe UI','Noto Sans JP',sans-serif;line-height:1.6;}\n");
		html.append("main{max-width:1100px;margin:0 auto;padding:32px 20px 64px;}\n");
		html.append("h1{font-size:1.6rem;margin:0 0 8px;}\n");
		html.append("p{margin:8px 0;}\n");
		html.append(".warn{border-left:4px solid var(--danger);background:#fff1f1;padding:10px 12px;}\n");
		html.append("table{width:100%;border-collapse:collapse;background:#fff;margin-top:16px;}\n");
		html.append("th,td{border-bottom:1px solid var(--line);padding:10px 12px;text-align:left;vertical-align:top;font-size:.92rem;}\n");
		html.append("th{background:#eceff3;font-weight:600;white-space:nowrap;}\n");
		html.append("td.url{word-break:break-all;}\n");
		html.append("a{color:var(--accent);}\n");
		html.append(".del{color:var(--danger);font-weight:600;}\n");
		html.append(".muted{color:var(--muted);}\n");
		html.append("code{background:#eef1f5;padding:1px 4px;border-radius:4px;word-break:break-all;}\n");
		html.append("</style>\n</head>\n<body>\n<main>\n");
		html.append("<h1>").append(escape(t.title())).append("</h1>\n");
		html.append("<p class=\"warn\">").append(t.warn()).append("</p>\n");
		html.append("<p>").append(String.format(t.stored(), MAX_ENTRIES, escape(jsonPath0().toString())))
				.append("</p>\n");

		if (entries.isEmpty()) {
			html.append("<p>").append(escape(t.empty())).append("</p>\n");
		} else {
			html.append("<table>\n<thead><tr><th>").append(escape(t.time()))
					.append("</th><th>").append(escape(t.host()))
					.append("</th><th>").append(escape(t.imageUrl()))
					.append("</th><th>").append(escape(t.delete()))
					.append("</th></tr></thead>\n<tbody>\n");
			for (Entry entry : entries) {
				html.append("<tr><td>").append(escape(entry.time())).append("</td><td>")
						.append(escape(entry.host())).append("</td><td class=\"url\"><a href=\"")
						.append(escape(entry.url())).append("\" target=\"_blank\" rel=\"noreferrer\">")
						.append(escape(entry.url())).append("</a></td><td>");

				if ("gyazo".equals(entry.host())) {
					if (entry.deleteUrl() != null && !entry.deleteUrl().isBlank()) {
						html.append("<a href=\"").append(escape(entry.deleteUrl()))
								.append("\" target=\"_blank\" rel=\"noreferrer\">").append(escape(t.openInGyazo())).append("</a>");
					} else {
						html.append(escape(t.openInGyazo()));
					}
					html.append("<br><span class=\"muted\">").append(escape(t.deleteOnGyazo())).append("</span>");
				} else if (entry.deleteUrl() != null && !entry.deleteUrl().isBlank()) {
					html.append("<a class=\"del\" href=\"").append(escape(entry.deleteUrl()))
							.append("\" target=\"_blank\" rel=\"noreferrer\">").append(escape(t.delete())).append("</a>");
					if (entry.deleteKey() != null && !entry.deleteKey().isBlank()) {
						html.append("<br>").append(String.format(t.key(), escape(entry.deleteKey())));
					}
				} else if (entry.deleteKey() != null && !entry.deleteKey().isBlank()) {
					html.append(String.format(t.key(), escape(entry.deleteKey())));
				} else {
					html.append(escape(t.noDeleteLink()));
				}
				html.append("</td></tr>\n");
			}
			html.append("</tbody>\n</table>\n");
		}
		html.append("</main>\n</body>\n</html>\n");
		return html.toString();
	}

	private static String escape(String value) {
		if (value == null) {
			return "";
		}
		return value.replace("&", "&amp;")
				.replace("<", "&lt;")
				.replace(">", "&gt;")
				.replace("\"", "&quot;")
				.replace("'", "&#39;");
	}
}
