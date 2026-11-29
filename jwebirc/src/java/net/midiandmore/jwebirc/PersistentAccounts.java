package net.midiandmore.jwebirc;

import java.io.Console;
import java.security.GeneralSecurityException;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.util.Base64;
import java.util.HashMap;
import java.util.Map;
import javax.crypto.SecretKeyFactory;
import javax.crypto.spec.PBEKeySpec;

/** Separate local credentials authorizing persistent connections, not IRC SASL accounts. */
public final class PersistentAccounts {
    private static final int ITERATIONS = 600000;
    private static final int MAX_ATTEMPTS = 5;
    private static final long WINDOW_MS = 300000L;
    private final Map<String, Account> accounts = new HashMap<>();

    private static final class Account {
        final byte[] salt;
        final byte[] hash;
        int attempts;
        long windowStart;

        Account(byte[] salt, byte[] hash) {
            this.salt = salt;
            this.hash = hash;
        }
    }

    public PersistentAccounts(String configured) {
        if (configured == null || configured.isBlank()) {
            return;
        }
        for (String item : configured.split(";", -1)) {
            String[] parts = item.trim().split(":", -1);
            if (parts.length != 3 || !parts[0].matches("[A-Za-z0-9._-]{1,64}")) {
                throw new IllegalArgumentException("Invalid persistent account entry");
            }
            byte[] salt;
            byte[] hash;
            try {
                salt = Base64.getDecoder().decode(parts[1]);
                hash = Base64.getDecoder().decode(parts[2]);
            } catch (IllegalArgumentException ex) {
                throw new IllegalArgumentException("Invalid persistent account encoding", ex);
            }
            if (salt.length != 16 || hash.length != 32
                    || accounts.putIfAbsent(parts[0], new Account(salt, hash)) != null) {
                throw new IllegalArgumentException("Invalid or duplicate persistent account");
            }
        }
    }

    public boolean isEmpty() {
        return accounts.isEmpty();
    }

    public boolean authenticate(String username, String password) {
        if (username == null || password == null || password.isBlank() || password.length() > 200) {
            return false;
        }
        Account account = accounts.get(username);
        if (account == null) {
            return false;
        }
        synchronized (account) {
            long now = System.currentTimeMillis();
            if (now - account.windowStart >= WINDOW_MS || now < account.windowStart) {
                account.windowStart = now;
                account.attempts = 0;
            }
            if (account.attempts >= MAX_ATTEMPTS) {
                return false;
            }
            account.attempts++;
            char[] chars = password.toCharArray();
            try {
                boolean valid = MessageDigest.isEqual(account.hash, derive(chars, account.salt));
                if (valid) {
                    account.attempts = 0;
                }
                return valid;
            } finally {
                java.util.Arrays.fill(chars, '\0');
            }
        }
    }

    private static byte[] derive(char[] password, byte[] salt) {
        PBEKeySpec spec = new PBEKeySpec(password, salt, ITERATIONS, 256);
        try {
            return SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256").generateSecret(spec).getEncoded();
        } catch (GeneralSecurityException ex) {
            throw new IllegalStateException("Cannot verify persistent account password", ex);
        } finally {
            spec.clearPassword();
        }
    }

    public static boolean sameOrigin(String origin, String scheme, String host, int port) {
        if (origin == null || scheme == null || host == null) {
            return false;
        }
        try {
            java.net.URI uri = new java.net.URI(origin);
            int originPort = uri.getPort() == -1 ? ("https".equalsIgnoreCase(uri.getScheme()) ? 443 : 80) : uri.getPort();
            return uri.getHost() != null && uri.getUserInfo() == null
                    && (uri.getPath() == null || uri.getPath().isEmpty())
                    && uri.getQuery() == null && uri.getFragment() == null
                    && scheme.equalsIgnoreCase(uri.getScheme()) && host.equalsIgnoreCase(uri.getHost())
                    && originPort == port;
        } catch (java.net.URISyntaxException ex) {
            return false;
        }
    }

    public static void main(String[] args) {
        if (args.length != 1 || !args[0].matches("[A-Za-z0-9._-]{1,64}")) {
            throw new IllegalArgumentException("Supply one account name (letters, digits, dot, underscore or hyphen)");
        }
        Console console = System.console();
        if (console == null) {
            throw new IllegalStateException("An interactive console is required");
        }
        char[] password = console.readPassword("Password for %s: ", args[0]);
        boolean blank = true;
        if (password != null) {
            for (char c : password) {
                if (!Character.isWhitespace(c)) {
                    blank = false;
                    break;
                }
            }
        }
        if (password == null || password.length == 0 || password.length > 200 || blank) {
            if (password != null) {
                java.util.Arrays.fill(password, '\0');
            }
            throw new IllegalArgumentException("Password must contain 1-200 non-blank characters");
        }
        try {
            byte[] salt = new byte[16];
            new SecureRandom().nextBytes(salt);
            System.out.println(args[0] + ":" + Base64.getEncoder().encodeToString(salt)
                    + ":" + Base64.getEncoder().encodeToString(derive(password, salt)));
        } finally {
            java.util.Arrays.fill(password, '\0');
        }
    }
}
