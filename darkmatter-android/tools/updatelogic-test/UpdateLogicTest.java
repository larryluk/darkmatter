import com.darkmatter.app.store.UpdateLogic;
import com.darkmatter.app.store.UpdateLogic.RemoteInfo;

public class UpdateLogicTest {
    static int passed = 0;
    static int failed = 0;

    static void check(boolean cond, String msg) {
        if (cond) { passed++; System.out.println("PASS  " + msg); }
        else { failed++; System.out.println("FAIL  " + msg); }
    }

    static final String SHA = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";

    public static void main(String[] args) {
        // ---- version name compare
        check(UpdateLogic.compareVersionNames("1.1.10", "1.1.9") > 0, "1.1.10 > 1.1.9");
        check(UpdateLogic.compareVersionNames("1.1.9", "1.1.10") < 0, "1.1.9 < 1.1.10");
        check(UpdateLogic.compareVersionNames("1.1.6", "1.1.6") == 0, "1.1.6 == 1.1.6");
        check(UpdateLogic.compareVersionNames("1.2", "1.1.9") > 0, "1.2 > 1.1.9");
        check(UpdateLogic.compareVersionNames("v1.1.6", "1.1.6") == 0, "v1.1.6 == 1.1.6");
        check(UpdateLogic.compareVersionNames("1.2.0", "1.2") == 0, "1.2.0 == 1.2");
        check(UpdateLogic.parseVersionName("v1.1.6").toString().equals("[1, 1, 6]"), "parseVersionName(v1.1.6)=[1,1,6]");

        // ---- isNewer (versionCode priority, then name)
        check(UpdateLogic.isNewer("1.1.6", 6, "1.1.5", 5), "1.1.6/6 newer than 1.1.5/5");
        check(!UpdateLogic.isNewer("1.1.5", 5, "1.1.6", 6), "1.1.5/5 not newer than 1.1.6/6");
        check(UpdateLogic.isNewer("1.1.5", 6, "1.1.6", 5), "versionCode 6 > 5 wins over older name");
        check(!UpdateLogic.isNewer("1.1.7", 5, "1.1.6", 6), "versionCode 5 < 6 not newer even if name higher");
        check(!UpdateLogic.isNewer("1.1.6", 6, "1.1.6", 6), "same versionCode+name not newer");
        check(UpdateLogic.isNewer("1.1.7", 6, "1.1.6", 6), "same code, newer name -> newer");
        check(UpdateLogic.isNewer("1.1.6", 0, "1.1.5", 5), "missing remote code falls back to name");
        check(!UpdateLogic.isNewer("1.1.5", 0, "1.1.6", 6), "missing remote code, older name -> not newer");
        check(UpdateLogic.isNewer("1.1.10", 0, "1.1.9", 0), "1.1.10 > 1.1.9 without codes");

        // ---- manifest parsing
        String valid = "{\"version\":\"1.1.6\",\"notes\":\"更新说明文本\",\"releasedAt\":\"2026-12-26T22:00:00Z\",\"platforms\":{\"macos\":{\"version\":\"1.1.6\",\"url\":\"https://example.com/m.zip\",\"size\":1,\"sha256\":\"" + SHA + "\"},\"android\":{\"version\":\"1.1.6\",\"versionCode\":6,\"url\":\"https://github.com/larryluk/darkmatter/releases/download/v1.1.6/DarkMatter-1.1.6-android.apk\",\"size\":123,\"sha256\":\"" + SHA + "\"},\"windows\":{\"version\":\"1.1.6\"}}}";
        RemoteInfo r = UpdateLogic.parseManifest(valid);
        check(r != null, "valid manifest parses");
        check(r != null && r.getVersion().equals("1.1.6"), "version = 1.1.6");
        check(r != null && r.getVersionCode() == 6, "versionCode = 6");
        check(r != null && r.getUrl().endsWith("DarkMatter-1.1.6-android.apk"), "android url parsed");
        check(r != null && r.getSize() == 123L, "size = 123");
        check(r != null && r.getSha256().equals(SHA), "sha256 parsed (lowercase)");
        check(r != null && r.getNotes().equals("更新说明文本"), "notes fallback to root");

        String platformNotes = "{\"version\":\"1.1.7\",\"platforms\":{\"android\":{\"version\":\"1.1.7\",\"versionCode\":7,\"url\":\"https://x/a.apk\",\"size\":10,\"sha256\":\"" + SHA.toUpperCase() + "\",\"notes\":\"android note\"}}}";
        RemoteInfo r2 = UpdateLogic.parseManifest(platformNotes);
        check(r2 != null && r2.getVersion().equals("1.1.7"), "platform version used");
        check(r2 != null && r2.getVersionCode() == 7, "platform versionCode used");
        check(r2 != null && r2.getSha256().equals(SHA), "uppercase sha normalized");
        check(r2 != null && r2.getNotes().equals("android note"), "android notes preferred");

        String noCode = "{\"version\":\"1.1.8\",\"platforms\":{\"android\":{\"version\":\"1.1.8\",\"url\":\"https://x/a.apk\",\"size\":10,\"sha256\":\"" + SHA + "\"}}}";
        RemoteInfo r3 = UpdateLogic.parseManifest(noCode);
        check(r3 != null && r3.getVersionCode() == 0, "missing versionCode -> 0");
        check(r3 != null && r3.getNotes().equals(""), "missing notes -> empty");

        // ---- invalid manifests must be rejected
        check(UpdateLogic.parseManifest("not json") == null, "malformed json -> null");
        check(UpdateLogic.parseManifest("{\"version\":\"1.1.6\",\"platforms\":{\"macos\":{}}}") == null, "missing android -> null");
        check(UpdateLogic.parseManifest("{\"platforms\":{\"android\":{\"url\":\"u\",\"size\":1,\"sha256\":\"" + SHA + "\"}}}") == null, "missing version -> null");
        check(UpdateLogic.parseManifest("{\"version\":\"1.1.6\",\"platforms\":{\"android\":{\"version\":\"1.1.6\",\"url\":\"\",\"size\":1,\"sha256\":\"" + SHA + "\"}}}") == null, "missing url -> null");
        check(UpdateLogic.parseManifest("{\"version\":\"1.1.6\",\"platforms\":{\"android\":{\"version\":\"1.1.6\",\"url\":\"u\",\"size\":0,\"sha256\":\"" + SHA + "\"}}}") == null, "size 0 -> null");
        check(UpdateLogic.parseManifest("{\"version\":\"1.1.6\",\"platforms\":{\"android\":{\"version\":\"1.1.6\",\"url\":\"u\",\"size\":1,\"sha256\":\"abc\"}}}") == null, "bad sha256 -> null");

        System.out.println("RESULT passed=" + passed + " failed=" + failed);
        if (failed > 0) System.exit(1);
    }
}
