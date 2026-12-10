package net.midiandmore.jwebirc;

import inet.ipaddr.IPAddress;
import inet.ipaddr.IPAddressString;
import jakarta.servlet.ServletContext;
import jakarta.servlet.ServletContextEvent;
import jakarta.servlet.ServletContextListener;
import java.io.IOException;
import java.net.InetAddress;
import java.net.Socket;
import java.nio.channels.FileChannel;
import java.nio.channels.FileLock;
import java.nio.channels.OverlappingFileLockException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.nio.file.StandardOpenOption;
import java.nio.file.attribute.PosixFileAttributeView;
import java.nio.file.attribute.PosixFileAttributes;
import java.security.GeneralSecurityException;
import java.util.Base64;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.logging.Level;
import java.util.logging.Logger;
import javax.crypto.Mac;
import javax.crypto.spec.SecretKeySpec;

/** Maintains a dedicated oidentd user configuration for active IRC sockets. */
public final class OidentdBridge implements ServletContextListener {
    private static final Logger LOG = Logger.getLogger(OidentdBridge.class.getName());
    private static final String ATTRIBUTE = OidentdBridge.class.getName();
    private static final String ALPHABET = "abcdefghijklmnopqrstuvwxyz234567";
    static final String HEADER = "# Managed by jWebIRC. Do not edit.\nglobal { hide }\n";
    private static final String MANAGED_RULE =
            "to \"[0-9a-zA-Z:.%_-]+\" fport [0-9]{1,5} lport [0-9]{1,5} \\{ reply \"i[a-z2-7]{12}\" \\}\n";
    private final Map<Target, String> replies = new LinkedHashMap<>();
    private byte[] key;
    private Path configFile;
    private String snapshot;
    private FileChannel lockChannel;
    private FileLock fileLock;
    private boolean available;

    private record Target(String address, int remotePort, int localPort) {}

    @Override
    public void contextInitialized(ServletContextEvent event) {
        ServletContext context = event.getServletContext();
        if (!Boolean.parseBoolean(context.getInitParameter("jwebirc.oidentdEnabled"))) {
            return;
        }
        try {
            byte[] secret = decodeKey(context.getInitParameter("jwebirc.oidentdKey"),
                    System.getenv("JWEBIRC_OIDENTD_KEY"));
            String configuredPath = context.getInitParameter("jwebirc.oidentdConfigPath");
            Path path = configuredPath == null || configuredPath.isBlank()
                    ? Path.of(System.getProperty("user.home"), ".oidentd.conf")
                    : Path.of(configuredPath);
            start(secret, path);
            context.setAttribute(ATTRIBUTE, this);
        } catch (IOException | IllegalArgumentException ex) {
            throw new IllegalStateException("Could not initialize oidentd configuration", ex);
        }
    }

    static byte[] decodeKey(String configured, String environment) {
        String encoded = configured != null ? configured : environment;
        if (encoded == null || encoded.isBlank()) {
            throw new IllegalStateException("jwebirc.oidentdKey or JWEBIRC_OIDENTD_KEY is required");
        }
        return Base64.getDecoder().decode(encoded.trim());
    }

    @Override
    public void contextDestroyed(ServletContextEvent event) {
        event.getServletContext().removeAttribute(ATTRIBUTE);
        shutdown();
    }

    synchronized void start(byte[] secret, Path path) throws IOException {
        if (secret.length < 32) {
            throw new IllegalStateException("The oidentd key must contain at least 32 bytes");
        }
        if (!path.isAbsolute() || !".oidentd.conf".equals(path.getFileName().toString())) {
            throw new IOException("oidentd configuration must be an absolute path to .oidentd.conf");
        }
        configFile = path.normalize();
        Path lockPath = configFile.resolveSibling(".oidentd.conf.jwebirc.lock");
        lockChannel = FileChannel.open(lockPath, StandardOpenOption.CREATE, StandardOpenOption.WRITE,
                LinkOption.NOFOLLOW_LINKS);
        try {
            try {
                fileLock = lockChannel.tryLock();
            } catch (OverlappingFileLockException ex) {
                throw new IOException("oidentd configuration is already in use", ex);
            }
            if (fileLock == null) {
                throw new IOException("oidentd configuration is already in use");
            }
            snapshot = readConfig();
            String normalized = snapshot.replace("\r\n", "\n");
            if (!normalized.endsWith("\n")) {
                normalized += "\n";
            }
            if (!normalized.startsWith(HEADER)
                    || !normalized.substring(HEADER.length()).matches("(?:" + MANAGED_RULE + ")*")) {
                throw new IOException("Refusing to overwrite an unmanaged oidentd configuration");
            }
            key = secret.clone();
            available = true;
            writeConfig(HEADER);
        } catch (IOException | RuntimeException ex) {
            releaseLock();
            throw ex;
        }
    }

    synchronized void shutdown() {
        if (available) {
            replies.clear();
            try {
                writeConfig(HEADER);
            } catch (IOException ex) {
                LOG.log(Level.SEVERE, "Could not remove oidentd entries; inspect the dedicated configuration", ex);
            }
        }
        replies.clear();
        available = false;
        releaseLock();
    }

    private void releaseLock() {
        try {
            if (fileLock != null) fileLock.release();
        } catch (IOException ex) {
            LOG.log(Level.WARNING, "Could not release oidentd configuration lock", ex);
        } finally {
            fileLock = null;
            if (lockChannel != null) {
                try {
                    lockChannel.close();
                } catch (IOException ex) {
                    LOG.log(Level.WARNING, "Could not close oidentd configuration lock", ex);
                }
                lockChannel = null;
            }
        }
    }

    static OidentdBridge from(ServletContext context) throws IOException {
        Object bridge = context.getAttribute(ATTRIBUTE);
        if (bridge instanceof OidentdBridge) {
            return (OidentdBridge) bridge;
        }
        if (Boolean.parseBoolean(context.getInitParameter("jwebirc.oidentdEnabled"))) {
            throw new IOException("oidentd configuration is not available");
        }
        return null;
    }

    Binding binding(String clientIp) throws IOException {
        IPAddress address = clientIp == null ? null : new IPAddressString(clientIp).getAddress();
        if (address == null || address.isMultiple()) {
            throw new IOException("Cannot determine a valid client IP for oidentd");
        }
        try {
            Mac mac = Mac.getInstance("HmacSHA256");
            mac.init(new SecretKeySpec(key, "HmacSHA256"));
            byte[] digest = mac.doFinal(address.getBytes());
            StringBuilder result = new StringBuilder("i");
            long bits = 0;
            for (int i = 0; i < 8; i++) {
                bits = (bits << 8) | (digest[i] & 0xffL);
            }
            for (int shift = 59; shift >= 4; shift -= 5) {
                result.append(ALPHABET.charAt((int) ((bits >>> shift) & 31)));
            }
            return new Binding(result.toString());
        } catch (GeneralSecurityException ex) {
            throw new IOException("Could not generate oidentd pseudonym", ex);
        }
    }

    final class Binding implements AutoCloseable {
        private final String reply;
        private Target target;

        private Binding(String reply) {
            this.reply = reply;
        }

        void register(Socket socket, InetAddress remoteAddress, int remotePort) throws IOException {
            synchronized (OidentdBridge.this) {
                if (!available) throw new IOException("oidentd configuration is not available");
                if (target != null) throw new IOException("oidentd binding already registered");
                Target next = new Target(remoteAddress.getHostAddress(), remotePort, socket.getLocalPort());
                if (replies.containsKey(next)) throw new IOException("Conflicting oidentd connection mapping");
                replies.put(next, reply);
                try {
                    writeConfig(renderConfig());
                    target = next;
                } catch (IOException ex) {
                    replies.remove(next);
                    available = false;
                    throw ex;
                }
            }
        }

        @Override
        public void close() {
            synchronized (OidentdBridge.this) {
                if (target == null) return;
                replies.remove(target);
                target = null;
                if (available) {
                    try {
                        writeConfig(renderConfig());
                    } catch (IOException ex) {
                        available = false;
                        LOG.log(Level.SEVERE, "Could not remove oidentd entry; inspect the dedicated configuration", ex);
                    }
                }
            }
        }
    }

    private String renderConfig() {
        StringBuilder text = new StringBuilder(HEADER);
        replies.forEach((target, reply) -> text.append("to \"").append(target.address())
                .append("\" fport ").append(target.remotePort())
                .append(" lport ").append(target.localPort())
                .append(" { reply \"").append(reply).append("\" }\n"));
        return text.toString();
    }

    private String readConfig() throws IOException {
        if (!Files.isRegularFile(configFile, LinkOption.NOFOLLOW_LINKS)) {
            throw new IOException("The dedicated .oidentd.conf must be an existing regular file");
        }
        return Files.readString(configFile, StandardCharsets.UTF_8);
    }

    private void writeConfig(String content) throws IOException {
        if (!snapshot.equals(readConfig())) {
            throw new IOException("The dedicated .oidentd.conf was modified externally");
        }
        PosixFileAttributeView view = Files.getFileAttributeView(configFile, PosixFileAttributeView.class,
                LinkOption.NOFOLLOW_LINKS);
        PosixFileAttributes attributes = view == null ? null : view.readAttributes();
        Path temp = Files.createTempFile(configFile.getParent(), ".jwebirc-oidentd-", ".tmp");
        try {
            if (attributes != null) {
                PosixFileAttributeView tempView = Files.getFileAttributeView(temp, PosixFileAttributeView.class);
                if (!tempView.readAttributes().owner().equals(attributes.owner())) {
                    throw new IOException("The .oidentd.conf must be owned by the Tomcat account");
                }
                tempView.setGroup(attributes.group());
                tempView.setPermissions(attributes.permissions());
            }
            Files.writeString(temp, content, StandardCharsets.UTF_8);
            Files.move(temp, configFile, StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING);
            snapshot = content;
        } finally {
            Files.deleteIfExists(temp);
        }
    }
}
