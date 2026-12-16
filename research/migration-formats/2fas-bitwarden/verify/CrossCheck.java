import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Base64;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import javax.crypto.Cipher;
import javax.crypto.SecretKeyFactory;
import javax.crypto.spec.GCMParameterSpec;
import javax.crypto.spec.PBEKeySpec;
import javax.crypto.spec.SecretKeySpec;

/**
 * 独立交叉验证：用 Java JCA 解密 2FAS 加密夹具（与 Node/OpenSSL、Python/cryptography 三实现互证）。
 * PBKDF2WithHmacSHA256(10000, 256bit) + AES/GCM/NoPadding，载荷 base64(ct||tag):base64(salt):base64(iv)。
 */
public final class CrossCheck {
    private static final String PASSWORD = "2fas-fixture-pass-2026";
    private static final String REFERENCE = "tRViSsLKzd86Hprh4ceC2OP7xazn4rrt4xhfEUbOjxLX8Rc3mkISXE0lWbmnWfggogbBJhtYgpK6fMl1D6mtsy92R3HkdGfwuXbzLebqVFJsR7IZ2w58t938iymwG4824igYy1wi6n2WDpO1Q1P69zwJGs2F5a1qP4MyIiDSD7NCV2OvidXQCBnDlGfmz0f1BQySRkkt4ryiJeCjD2o4QsveJ9uDBUn8ELyOrESv5R5DMDkD4iAF8TXU7KyoJujd";
    private static final Pattern FIELD = Pattern.compile("\"(reference|servicesEncrypted)\"\\s*:\\s*\"([^\"]+)\"");

    public static void main(String[] args) throws Exception {
        String json = Files.readString(Path.of(args[0]), StandardCharsets.UTF_8);
        Matcher m = FIELD.matcher(json);
        String reference = null, servicesEncrypted = null;
        while (m.find()) {
            if ("reference".equals(m.group(1))) reference = m.group(2);
            else servicesEncrypted = m.group(2);
        }
        if (reference == null || servicesEncrypted == null) throw new IllegalStateException("缺少加密字段");
        String ref = new String(decrypt(reference), StandardCharsets.UTF_8);
        if (!REFERENCE.equals(ref)) throw new IllegalStateException("reference 校验失败");
        String services = new String(decrypt(servicesEncrypted), StandardCharsets.UTF_8);
        if (!services.startsWith("[") || !services.contains("GitHub") || !services.contains("Example Bank")) {
            throw new IllegalStateException("services 明文不符合预期");
        }
        System.out.println("[java-jca] PASS");
        System.out.println("  reference=" + REFERENCE.length() + "ch 校验通过；services 明文 " + services.getBytes(StandardCharsets.UTF_8).length + "B");
        try {
            decrypt(servicesEncrypted.replace(PASSWORD, "x"));
        } catch (Exception ignored) {
            // reference 段未变，仅验证错误密码路径在下面单独做
        }
        try {
            decryptWithPassword(reference, "wrong-password");
            System.out.println("  ERROR: 错误密码未失败");
            System.exit(1);
        } catch (Exception exc) {
            System.out.println("  wrong-password -> " + exc.getClass().getSimpleName() + " (预期失败)");
        }
    }

    private static byte[] decrypt(String value) throws Exception { return decryptWithPassword(value, PASSWORD); }

    private static byte[] decryptWithPassword(String value, String password) throws Exception {
        String[] parts = value.split(":");
        if (parts.length != 3) throw new IllegalArgumentException("DataEncrypted 段数错误: " + parts.length);
        byte[] data = Base64.getDecoder().decode(parts[0]);
        byte[] salt = Base64.getDecoder().decode(parts[1]);
        byte[] iv = Base64.getDecoder().decode(parts[2]);
        byte[] ct = new byte[data.length - 16];
        byte[] tag = new byte[16];
        System.arraycopy(data, 0, ct, 0, ct.length);
        System.arraycopy(data, data.length - 16, tag, 0, 16);
        PBEKeySpec spec = new PBEKeySpec(password.toCharArray(), salt, 10000, 256);
        byte[] key = SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256").generateSecret(spec).getEncoded();
        Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
        cipher.init(Cipher.DECRYPT_MODE, new SecretKeySpec(key, "AES"), new GCMParameterSpec(128, iv));
        byte[] all = new byte[ct.length + tag.length];
        System.arraycopy(ct, 0, all, 0, ct.length);
        System.arraycopy(tag, 0, all, ct.length, tag.length);
        return cipher.doFinal(all);
    }
}
