package net.midiandmore.jwebirc;

import inet.ipaddr.AddressStringException;
import inet.ipaddr.IPAddress;
import inet.ipaddr.IPAddressString;
import jakarta.json.Json;
import java.io.IOException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpSession;
import jakarta.websocket.CloseReason;
import jakarta.websocket.EndpointConfig;
import jakarta.websocket.HandshakeResponse;
import jakarta.websocket.OnClose;
import jakarta.websocket.OnError;
import jakarta.websocket.OnMessage;
import jakarta.websocket.OnOpen;
import jakarta.websocket.Session;
import jakarta.websocket.PongMessage;
import jakarta.websocket.server.HandshakeRequest;
import jakarta.websocket.server.ServerEndpoint;
import jakarta.websocket.server.ServerEndpointConfig;
import jakarta.enterprise.concurrent.ContextService;
import jakarta.enterprise.concurrent.ManagedExecutorService;
import jakarta.enterprise.concurrent.ManagedScheduledExecutorService;
import java.io.StringReader;
import java.io.StringWriter;
import java.io.Writer;
import java.net.Inet6Address;
import java.net.InetAddress;
import java.net.UnknownHostException;
import java.util.ArrayList;
import java.util.Enumeration;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ScheduledFuture;
import java.util.concurrent.TimeUnit;
import java.util.logging.Level;
import java.util.logging.Logger;

/**
 * Adds a irc webchat function
 *
 * @author Andreas Pschorn
 */
@ServerEndpoint(value = "/Webchat", configurator = Webchat.ChatHandshake.class)
public class Webchat {

    private static final Logger LOGGER = Logger.getLogger(Webchat.class.getName());
    private static final long DEFAULT_RECONNECT_GRACE_MS = 30000L;
    private static final Map<String, ReconnectContext> RECONNECT_CONTEXTS = new ConcurrentHashMap<>();
    private static final Set<String> CONNECTION_RESERVATIONS = ConcurrentHashMap.newKeySet();

    /**
     * Jakarta Concurrency managed scheduled executor used for the reconnect grace window.
     * Resolved lazily because WebSocket endpoints are not CDI injection targets.
     */
    private static volatile ManagedScheduledExecutorService reconnectScheduler;

    /**
     * Resolves the managed scheduled executor from CDI. WebSocket endpoints are not
     * injection targets, so the managed bean is looked up programmatically. The
     * Jakarta Concurrency provider manages the thread lifecycle (naming, daemon
     * behaviour, shutdown on undeploy).
     */
    private static ManagedScheduledExecutorService getReconnectScheduler() {
        if (reconnectScheduler == null) {
            synchronized (Webchat.class) {
                if (reconnectScheduler == null) {
                    reconnectScheduler = ConcurrencyResources.reconnectScheduler();
                }
            }
        }
        return reconnectScheduler;
    }

    private static volatile ManagedExecutorService ircExecutor;

    /**
     * Resolves the managed executor for running the IRC read loop. The Jakarta Concurrency
     * provider owns the worker thread lifecycle and applies the container thread context
     * instead of creating a raw {@link java.lang.Thread}.
     */
    private static ManagedExecutorService getManagedExecutor() {
        if (ircExecutor == null) {
            synchronized (Webchat.class) {
                if (ircExecutor == null) {
                    ircExecutor = ConcurrencyResources.ircExecutor();
                }
            }
        }
        return ircExecutor;
    }

    private static final class ReconnectContext {
        private final String key;
        private final IrcParser parser;
        private final IrcThread ircThread;
        private final boolean persistent;
        private ScheduledFuture<?> cleanupTask;
        private boolean attached;
        private Session attachedSession;

        private ReconnectContext(String key, IrcParser parser, IrcThread ircThread, boolean persistent) {
            this.key = key;
            this.parser = parser;
            this.ircThread = ircThread;
            this.persistent = persistent;
        }
    }

    /**
     * Tells whether the HTTP session owns a running persistent IRC connection that a
     * browser can be re-attached to.
     *
     * @param httpSessionId the HTTP session id
     * @return true if a persistent IRC session is running
     */
    public static boolean hasPersistentSession(String httpSessionId) {
        if (httpSessionId == null) {
            return false;
        }
        ReconnectContext context = RECONNECT_CONTEXTS.get(httpSessionId);
        return context != null && context.persistent && context.ircThread != null
                && context.ircThread.getTask() != null && !context.ircThread.getTask().isDone();
    }

    public static boolean hasActiveSession(String httpSessionId) {
        if (httpSessionId == null) {
            return false;
        }
        ReconnectContext context = RECONNECT_CONTEXTS.get(httpSessionId);
        return context != null && context.ircThread != null
                && (context.ircThread.getTask() == null || !context.ircThread.getTask().isDone());
    }

    public static boolean hasActiveSession(String httpSessionId, String connectionId) {
        if (httpSessionId == null || connectionId == null || !isValidConnectionId(connectionId)) {
            return false;
        }
        ReconnectContext context = RECONNECT_CONTEXTS.get(httpSessionId + "::" + connectionId);
        return context != null && context.ircThread != null
                && (context.ircThread.getTask() == null || !context.ircThread.getTask().isDone());
    }

    public static boolean hasAnyActiveSession(String httpSessionId) {
        if (httpSessionId == null) {
            return false;
        }
        String connectionPrefix = httpSessionId + "::";
        synchronized (CONNECTION_RESERVATIONS) {
            return CONNECTION_RESERVATIONS.stream().anyMatch(key -> key.startsWith(connectionPrefix))
                    || RECONNECT_CONTEXTS.containsKey(httpSessionId);
        }
    }

    private static boolean isValidConnectionId(String connectionId) {
        try {
            return java.util.UUID.fromString(connectionId).toString().equalsIgnoreCase(connectionId);
        } catch (IllegalArgumentException ex) {
            return false;
        }
    }

    private HttpSession httpSession;
    private Session session;
    private String cat;
    private Map<String, List<String>> map;
    private IrcParser parser;
    private IrcThread ircThread;

    /**
     * Opens a webchat session
     *
     * @param session The session
     * @param config The config
     */
    @OnOpen
    public void onOpen(Session session, EndpointConfig config) {
        setSession(session);
        setMap(session.getRequestParameterMap());
        var hs = (HttpSession) config.getUserProperties()
                .get(HttpSession.class.getName());
        setHttpSession(hs);

        if (hs == null) {
            LOGGER.log(Level.SEVERE, "WebSocket opened without HTTP session; cannot continue");
            closeSessionWithError(session, "No HTTP session available");
            return;
        }

        if (isPersistentSession()
                && !Boolean.TRUE.equals(config.getUserProperties().get("jwebirc.persistentOriginAllowed"))) {
            LOGGER.log(Level.WARNING, "Rejected persistent WebSocket connection with an invalid origin");
            closeSessionWithError(session, "Invalid WebSocket origin");
            return;
        }

        String connectionId = getConnectionId();
        if (INVALID_CONNECTION_ID.equals(connectionId)) {
            closeSessionWithError(session, "Invalid connection identifier");
            return;
        }

        String reconnectKey = getReconnectKey();
        if (reconnectKey == null) {
            closeSessionWithError(session, "Invalid WebSocket connection identity");
            return;
        }
        int maxConnections = getMaxConnections();
        if (!reserveConnection(reconnectKey, maxConnections)) {
            closeSessionWithError(session, "Maximum number of IRC connections reached");
            return;
        }
        if (tryResumeReconnectContext(reconnectKey, session)) {
            return;
        }
        
        // Load configuration from HTTP session
        WebchatConfig webchatConfig = loadWebchatConfig();
        if (webchatConfig == null) {
            releaseConnection(reconnectKey);
            closeSessionWithError(session, "Failed to load webchat configuration");
            return;
        }
        
        // Process forwarded headers and IP addresses
        processForwardedHeaders(config, webchatConfig);
        
        // Configure session timeout
        configureSessionTimeout(webchatConfig.sessionTimeout);
        
        // Initialize IRC parser
        if (!initializeIrcParser(session, webchatConfig)) {
            releaseConnection(reconnectKey);
            resetPersistentSessionState();
            return; // Error occurred, session closed
        }
        
        // Setup login parameters
        setupLoginParameters(webchatConfig);
    }

    private void closeSessionWithError(Session session, String message) {
        try {
            if (session != null && session.isOpen()) {
                session.getBasicRemote().sendText(Json.createObjectBuilder()
                        .add("category", "error")
                        .add("target", "")
                        .add("message", message)
                        .build().toString());
                session.close();
            }
        } catch (IOException e) {
            LOGGER.log(Level.WARNING, "Error closing session after null session error", e);
        }
    }
    
    private static class WebchatConfig {
        int sessionTimeout;
        int nickLength;
        String host;
        String bind;
        String bindIpv6;
        int port;
        boolean ssl;
        String ircWebSocketUrl;
        String ircWebSocketOrigin;
        String serverPassword;
        String ident;
        String user;
        String password;
        String hostname;
        String ip;
        String realname;
        String forwardedForHeader;
        String forwardedForIps;
        String webircMode;
        String webircCgi;
        String hmac;
        boolean webircIncludeSecure;
        String useSasl;
        String saslMechanism;
        String saslUsername;
        String saslPassword;
        String useServiceLogin;
        String serviceLoginAccount;
        String serviceLoginPassword;
        String nick;
        String channel;
        boolean persistent;
        boolean customServer;
    }

    private static final String INVALID_CONNECTION_ID = "";

    private String getConnectionId() {
        List<String> values = map != null ? map.get("connectionId") : null;
        if (values == null || values.isEmpty() || values.get(0) == null || values.get(0).isBlank()) {
            return null;
        }
        String value = values.get(0);
        try {
            return java.util.UUID.fromString(value).toString().equalsIgnoreCase(value) ? value : INVALID_CONNECTION_ID;
        } catch (IllegalArgumentException ex) {
            return INVALID_CONNECTION_ID;
        }
    }

    private Object getHttpAttribute(String name) {
        HttpSession hs = getHttpSession();
        String connectionId = getConnectionId();
        if (hs == null) {
            return null;
        }
        if (connectionId != null && !INVALID_CONNECTION_ID.equals(connectionId)) {
            Object scoped = hs.getAttribute("jwebirc.connection." + connectionId + "." + name);
            if (scoped != null) {
                return scoped;
            }
        }
        return hs.getAttribute(name);
    }

    private String getHttpAttributeName(String name) {
        String connectionId = getConnectionId();
        return connectionId != null && !INVALID_CONNECTION_ID.equals(connectionId)
                ? "jwebirc.connection." + connectionId + "." + name
                : name;
    }

    private int getMaxConnections() {
        HttpSession hs = getHttpSession();
        if (hs == null) {
            return 3;
        }
        Object configured = hs.getAttribute("jwebirc_max_connections");
        if (configured == null) {
            return 3;
        }
        try {
            return Math.max(1, Math.min(10, Integer.parseInt(configured.toString())));
        } catch (NumberFormatException ex) {
            LOGGER.log(Level.WARNING, "Invalid maximum IRC connection limit; using 3", ex);
            return 3;
        }
    }

    private boolean reserveConnection(String reconnectKey, int maximum) {
        String reservationKey = reconnectKey;
        if (!reconnectKey.contains("::")) {
            reservationKey = reconnectKey + "::default";
        }
        String sessionPrefix = reservationKey.substring(0, reservationKey.lastIndexOf("::") + 2);
        synchronized (CONNECTION_RESERVATIONS) {
            if (CONNECTION_RESERVATIONS.contains(reservationKey)) {
                return RECONNECT_CONTEXTS.containsKey(reconnectKey);
            }
            long reserved = CONNECTION_RESERVATIONS.stream().filter(key -> key.startsWith(sessionPrefix)).count();
            if (reserved >= maximum) {
                return false;
            }
            CONNECTION_RESERVATIONS.add(reservationKey);
            return true;
        }
    }

    private void releaseConnection(String reconnectKey) {
        String reservationKey = reconnectKey.contains("::") ? reconnectKey : reconnectKey + "::default";
        CONNECTION_RESERVATIONS.remove(reservationKey);
    }
    
    private WebchatConfig loadWebchatConfig() {
        HttpSession hs = getHttpSession();
        if (hs == null) {
            LOGGER.log(Level.SEVERE, "Cannot load webchat config: HTTP session is null");
            return null;
        }
        WebchatConfig config = new WebchatConfig();
        try {
            Object sessionTimeoutAttr = getHttpAttribute("webchat_session_timeout");
            if (sessionTimeoutAttr != null) {
                config.sessionTimeout = Integer.parseInt(sessionTimeoutAttr.toString());
            } else {
                config.sessionTimeout = 300000;
            }
        } catch (IllegalStateException | NumberFormatException ex) {
            LOGGER.log(Level.WARNING, "Invalid webchat session timeout, using default", ex);
            config.sessionTimeout = 300000;
        }
        Object nickLengthAttr = getHttpAttribute("webchat_nick_length");
        config.nickLength = 15;
        if (nickLengthAttr instanceof String nickLengthValue) {
            try {
                config.nickLength = Math.max(1, Integer.parseInt(nickLengthValue));
            } catch (NumberFormatException ex) {
                Logger.getLogger(Webchat.class.getName()).log(Level.FINE, ex,
                        () -> "Ignoring invalid configured nick length: " + nickLengthValue);
            }
        }
        config.host = (String) getHttpAttribute("webchat_host");
        config.bind = (String) getHttpAttribute("webchat_bind");
        config.bindIpv6 = (String) getHttpAttribute("webchat_bind_ipv6");
        config.ircWebSocketUrl = (String) getHttpAttribute("irc_websocket_url");
        config.ircWebSocketOrigin = (String) getHttpAttribute("irc_websocket_origin");
        try {
            Object portAttr = getHttpAttribute("webchat_port");
            if (portAttr != null) {
                config.port = Integer.parseInt(portAttr.toString());
            } else {
                config.port = 6669;
            }
        } catch (IllegalStateException | NumberFormatException ex) {
            LOGGER.log(Level.WARNING, "Invalid webchat port, using default 6669", ex);
            config.port = 6669;
        }
        
        // Parse SSL flag robustly: case-insensitive, handle null, trim whitespace, and log debug info
        Object sslAttr = getHttpAttribute("webchat_ssl");
        config.ssl = false;
        if (sslAttr != null) {
            String sslStr = sslAttr.toString().trim();
            config.ssl = sslStr.equalsIgnoreCase("true") || sslStr.equalsIgnoreCase("1") || sslStr.equalsIgnoreCase("yes");
            Logger.getLogger(Webchat.class.getName()).log(Level.FINE, 
                "Parsed SSL flag from session: {0} (type: {1}) -> {2}", 
                new Object[]{sslAttr, sslAttr.getClass().getSimpleName(), config.ssl});
        } else {
            Logger.getLogger(Webchat.class.getName()).log(Level.FINE, "SSL flag not set in session (null)");
        }
        
        config.serverPassword = (String) getHttpAttribute("webchat_server_password");
        config.ident = (String) getHttpAttribute("webchat_ident");
        config.user = (String) getHttpAttribute("webchat_user");
        config.password = (String) getHttpAttribute("webchat_password");
        config.hostname = (String) getHttpAttribute("hostname");
        config.ip = (String) getHttpAttribute("ip");
        config.realname = (String) getHttpAttribute("webchat_realname");
        config.forwardedForHeader = (String) getHttpAttribute("forwarded_for_header");
        config.forwardedForIps = (String) getHttpAttribute("forwarded_for_ips");
        config.webircMode = (String) getHttpAttribute("webchat_mode");
        config.webircCgi = (String) getHttpAttribute("webchat_cgi");
        config.hmac = (String) getHttpAttribute("hmac_temporal");
        
        // Parse WEBIRC :secure flag setting (defaults to true)
        Object webircSecureAttr = getHttpAttribute("webirc_include_secure");
        config.webircIncludeSecure = true;  // Default to true
        if (webircSecureAttr != null) {
            String secureStr = webircSecureAttr.toString().trim();
            config.webircIncludeSecure = secureStr.equalsIgnoreCase("true") || secureStr.equalsIgnoreCase("1") || secureStr.equalsIgnoreCase("yes");
        }
        
        config.useSasl = (String) getHttpAttribute("use_sasl");
        config.saslMechanism = (String) getHttpAttribute("sasl_mechanism");
        config.saslUsername = (String) getHttpAttribute("sasl_username");
        config.saslPassword = (String) getHttpAttribute("sasl_password");
        config.useServiceLogin = (String) getHttpAttribute("use_service_login");
        config.serviceLoginAccount = (String) getHttpAttribute("service_login_account");
        config.serviceLoginPassword = (String) getHttpAttribute("service_login_password");
        config.nick = (String) getHttpAttribute("param-nick");
        config.channel = (String) getHttpAttribute("param-channel");
        config.persistent = isPersistentSession();
        config.customServer = "true".equals(getHttpAttribute("custom_irc_server"));
        if (config.customServer) {
            String enabled = hs.getServletContext().getInitParameter("jwebirc.customServersEnabled");
            if (enabled == null || !"true".equalsIgnoreCase(enabled.trim())) {
                LOGGER.log(Level.WARNING, "Custom IRC server requested while the feature is disabled");
                return null;
            }
            Object host = getHttpAttribute("custom_irc_host");
            Object port = getHttpAttribute("custom_irc_port");
            Object tls = getHttpAttribute("custom_irc_tls");
            if (!(host instanceof String) || !(port instanceof Integer) || !(tls instanceof Boolean)) {
                LOGGER.log(Level.WARNING, "Invalid custom IRC server session configuration");
                return null;
            }
            try {
                CustomIrcServer server = new CustomIrcServer((String) host, port.toString(), (Boolean) tls);
                config.host = server.host();
                config.port = server.port();
                config.ssl = server.tls();
            } catch (IllegalArgumentException ex) {
                LOGGER.log(Level.WARNING, "Invalid custom IRC server session configuration", ex);
                return null;
            }
            config.ircWebSocketUrl = "";
            config.ircWebSocketOrigin = "";
            config.serverPassword = "";
            config.webircMode = "";
            config.password = "";
            config.webircCgi = "";
        }
        return config;
    }
    
    private void processForwardedHeaders(EndpointConfig config, WebchatConfig webchatConfig) {
        if (webchatConfig.forwardedForHeader == null || webchatConfig.forwardedForHeader.isBlank()
                || webchatConfig.forwardedForIps == null || webchatConfig.forwardedForIps.isBlank()) {
            return;
        }
        Object forwardedHeader = config.getUserProperties().get(webchatConfig.forwardedForHeader.toLowerCase());
        Object remoteAddress = config.getUserProperties().get("ip");
        String proxyPeerIp = remoteAddress instanceof String ? (String) remoteAddress : webchatConfig.ip;
        String forwardedIp = forwardedHeader instanceof String
                ? resolveForwardedClientIp((String) forwardedHeader, proxyPeerIp, webchatConfig.forwardedForIps)
                : null;
        if (forwardedIp != null) {
            webchatConfig.ip = forwardedIp;
            webchatConfig.hostname = forwardedIp;
            try {
                webchatConfig.hostname = InetAddress.getByName(forwardedIp).getHostName();
            } catch (UnknownHostException ex) {
                LOGGER.log(Level.FINE, "Could not reverse resolve forwarded client IP to hostname", ex);
            }
        }
        
        // Parse and normalize IP addresses
        webchatConfig.ip = normalizeIpAddress(webchatConfig.ip);
        webchatConfig.hostname = normalizeIpAddress(webchatConfig.hostname);
    }

    static String resolveForwardedClientIp(String forwardedFor, String remoteAddress, String trustedProxyIps) {
        if (forwardedFor == null || forwardedFor.isBlank() || remoteAddress == null
                || trustedProxyIps == null || trustedProxyIps.isBlank()) {
            return null;
        }

        IPAddress peer = parseIpAddress(remoteAddress);
        if (peer == null) {
            return null;
        }

        List<IPAddress> trustedRanges = new ArrayList<>();
        for (String configuredRange : trustedProxyIps.split(",")) {
            String range = configuredRange.trim();
            if (range.isEmpty()) {
                continue;
            }
            try {
                trustedRanges.add(new IPAddressString(range).toAddress());
            } catch (AddressStringException ex) {
                LOGGER.log(Level.WARNING, "Ignoring invalid trusted proxy address or CIDR: {0}", range);
            }
        }
        if (!isTrustedProxy(peer, trustedRanges)) {
            return null;
        }

        IPAddress client = peer;
        String[] forwardedAddresses = forwardedFor.split(",");
        for (int i = forwardedAddresses.length - 1; i >= 0; i--) {
            if (!isTrustedProxy(client, trustedRanges)) {
                break;
            }
            client = parseIpAddress(forwardedAddresses[i]);
            if (client == null) {
                LOGGER.log(Level.WARNING, "Ignoring invalid IP in forwarded-for header");
                return null;
            }
        }
        try {
            return InetAddress.getByName(client.toNormalizedString()).getHostAddress();
        } catch (UnknownHostException ex) {
            LOGGER.log(Level.WARNING, "Could not convert forwarded client IP to a socket address", ex);
            return null;
        }
    }

    private static IPAddress parseIpAddress(String address) {
        String value = address.trim();
        if (value.isEmpty() || value.contains("/")) {
            return null;
        }
        int zoneIndex = value.indexOf('%');
        if (zoneIndex >= 0) {
            value = value.substring(0, zoneIndex);
        }
        try {
            return new IPAddressString(value).toAddress();
        } catch (AddressStringException ex) {
            return null;
        }
    }

    private static boolean isTrustedProxy(IPAddress address, List<IPAddress> trustedRanges) {
        for (IPAddress range : trustedRanges) {
            if (range.contains(address)) {
                return true;
            }
        }
        return false;
    }
    
    private String normalizeIpAddress(String address) {
        if (address == null || !address.contains(":")) {
            return address;
        }
        // Remove zone ID if present (e.g., fe80::1%eth0 -> fe80::1)
        if (address.contains("%")) {
            address = address.substring(0, address.indexOf("%"));
        }
        return parseIpv6(address);
    }
    
    private void configureSessionTimeout(int sessionTimeout) {
        long timeoutMillis = sessionTimeout;
        if (timeoutMillis < 300000) { // Less than 5 minutes
            timeoutMillis = 300000; // Set to 5 minutes minimum
            Logger.getLogger(Webchat.class.getName()).log(Level.INFO, 
                "Session timeout adjusted from {0}ms to {1}ms", new Object[]{sessionTimeout, timeoutMillis});
        }
        Session currentSession = getSession();
        if (currentSession != null && currentSession.isOpen()) {
            currentSession.setMaxIdleTimeout(timeoutMillis);
        }
    }
    
    private boolean initializeIrcParser(Session session, WebchatConfig config) {
        if ((config.ircWebSocketUrl == null || config.ircWebSocketUrl.isBlank())
                && (config.host == null || config.host.isBlank())) {
            Logger.getLogger(Webchat.class.getName()).log(Level.SEVERE, "IRC host is not configured");
            try {
                session.getBasicRemote().sendText(Json.createObjectBuilder()
                        .add("category", "error")
                        .add("target", "")
                        .add("message", "IRC host is not configured")
                        .build().toString());
                session.close();
            } catch (IOException e) {
                // Ignore
            }
            return false;
        }
        try {
            OidentdBridge bridge = OidentdBridge.from(getHttpSession().getServletContext());
            OidentdBridge.Binding identBinding = bridge == null ? null : bridge.binding(config.ip);
            setParser(new IrcParser(config.host, config.port, config.ssl, config.serverPassword, 
                    config.ident, config.user, config.password, config.webircMode, config.webircCgi, config.hmac,
                    config.ircWebSocketUrl, config.ircWebSocketOrigin, config.customServer,
                    config.bind, config.bindIpv6, identBinding));
            
            // Set WEBIRC :secure flag configuration
            getParser().setWebircIncludeSecure(config.webircIncludeSecure);
            getParser().setPersistent(config.persistent);
            
            // Set SASL parameters if enabled
            // The optional services login replaces SASL when enabled
            HttpSession loginSession = getHttpSession();
            String serviceLoginEnabled = loginSession == null ? null
                    : loginSession.getServletContext().getInitParameter("jwebirc.serviceLoginEnabled");
            boolean serviceLoginConfigured = serviceLoginEnabled != null && "true".equalsIgnoreCase(serviceLoginEnabled.trim());
            if (serviceLoginConfigured) {
                getParser().setUseSasl(false);
                if ("true".equals(config.useServiceLogin)) {
                    String effectiveAccount = config.serviceLoginAccount;
                    if (effectiveAccount == null || effectiveAccount.isBlank()) {
                        effectiveAccount = config.nick;
                    }
                    getParser().setServiceLogin(
                            loginSession.getServletContext().getInitParameter("jwebirc.serviceLoginCommand"),
                            effectiveAccount, config.serviceLoginPassword);
                }
            } else if (config.useSasl != null && config.useSasl.equals("true")) {
                String effectiveSaslUsername = config.saslUsername;
                if (effectiveSaslUsername == null || effectiveSaslUsername.isBlank()) {
                    if (config.nick != null && !config.nick.isBlank()) {
                        effectiveSaslUsername = config.nick;
                    } else {
                        effectiveSaslUsername = config.user;
                    }
                }
                getParser().setUseSasl(true);
                getParser().setSaslUsername(effectiveSaslUsername != null ? effectiveSaslUsername : "");
                getParser().setSaslPassword(config.saslPassword != null ? config.saslPassword : "");
                
                // Set SASL mechanism (default to PLAIN if not specified)
                String mechanism = config.saslMechanism;
                if (mechanism == null || mechanism.isBlank()) {
                    mechanism = "PLAIN";
                }
                getParser().setSaslMechanism(mechanism);
                Logger.getLogger(Webchat.class.getName()).log(Level.INFO, "SASL enabled with mechanism: {0}", mechanism);
            } else {
                getParser().setUseSasl(false);
            }
            
            getParser().setServerNickLength(config.nickLength);
            getParser().setHostname(config.hostname);
            getParser().setIp(config.ip);
            getParser().setRealname(config.realname);
            HttpSession hs = getHttpSession();
            if (hs != null) {
                hs.removeAttribute(getHttpAttributeName("sasl_password"));
                hs.removeAttribute(getHttpAttributeName("sasl_username"));
                hs.removeAttribute(getHttpAttributeName("use_sasl"));
                hs.removeAttribute(getHttpAttributeName("service_login_password"));
                hs.removeAttribute(getHttpAttributeName("service_login_account"));
                hs.removeAttribute(getHttpAttributeName("use_service_login"));
            }
            return true;
        } catch (IOException ex) {
            Logger.getLogger(Webchat.class.getName()).log(Level.SEVERE, "Failed to connect to IRC server: " + ex.getMessage(), ex);
            try {
                session.getBasicRemote().sendText(Json.createObjectBuilder()
                        .add("category", "error")
                        .add("target", "")
                        .add("message", "Connection failed: " + ex.getMessage())
                        .build().toString());
                session.close();
            } catch (IOException e) {
                // Ignore
            }
            return false;
        }
    }
    
    private void setupLoginParameters(WebchatConfig config) {
        String channel = config.channel;
        if (channel != null) {
            var sb = new StringBuilder();
            if (channel.contains(",")) {
                var arr = channel.split(",");
                for (var elem : arr) {
                    sb.append("#");
                    sb.append(elem);
                    sb.append(",");
                }
                channel = sb.substring(0, sb.length() - 1);
            } else {
                channel = "#" + channel;
            }
        }
        var p = getParser();
        if (p == null) {
            LOGGER.log(Level.SEVERE, "Cannot setup login parameters: parser is null");
            return;
        }
        p.setLoginChannels(channel);
        setIrcThread(new IrcThread(p, config.nick, getSession(), getManagedExecutor(),
                () -> finishIrcSession(p)));
        registerReconnectContext();
        if (getIrcThread().getTask() != null && getIrcThread().getTask().isDone()) {
            RECONNECT_CONTEXTS.values().removeIf(context -> {
                if (context.parser == p) {
                    releaseConnection(context.key);
                    return true;
                }
                return false;
            });
        }
    }

    private void finishIrcSession(IrcParser parser) {
        RECONNECT_CONTEXTS.values().removeIf(context -> {
            if (context.parser == parser) {
                releaseConnection(context.key);
                return true;
            }
            return false;
        });
        resetPersistentSessionState();
    }

    private void resetPersistentSessionState() {
        HttpSession hs = getHttpSession();
        if (hs == null) {
            return;
        }
        try {
            if (isPersistentSession()) {
                Object originalTimeout = hs.getAttribute("webchat_original_session_timeout");
                if (originalTimeout instanceof Integer timeout) {
                    hs.setMaxInactiveInterval(timeout);
                }
                hs.removeAttribute("webchat_original_session_timeout");
                hs.setAttribute("webchat_persistent_connection", "false");
            }
        } catch (IllegalStateException ex) {
            LOGGER.log(Level.FINE, "HTTP session already invalidated while cleaning up persistent session", ex);
        }
    }

    private boolean isPersistentSession() {
        HttpSession hs = getHttpSession();
        if (hs == null) {
            return false;
        }
        try {
            Object value = hs.getAttribute("webchat_persistent_connection");
            return value != null && "true".equalsIgnoreCase(value.toString().trim());
        } catch (IllegalStateException ex) {
            LOGGER.log(Level.FINE, "HTTP session already invalidated while checking persistent mode", ex);
            return false;
        }
    }

    private boolean isMissedOnlyReplay() {
        List<String> values = map == null ? null : map.get("replay");
        return values != null && values.contains("missed");
    }

    /**
     * Marks the persistent IRC session as running without a browser. The IRC connection
     * stays open until the IRC server closes it, for example after /QUIT.
     */
    private void detachPersistent() {
        String reconnectKey = getReconnectKey();
        if (reconnectKey == null || reconnectKey.isBlank()) {
            return;
        }
        ReconnectContext context = RECONNECT_CONTEXTS.get(reconnectKey);
        if (context == null) {
            return;
        }
        synchronized (context) {
            if (context.attachedSession != null && context.attachedSession != getSession()) {
                return;
            }
            context.attached = false;
            context.attachedSession = null;
        }
        LOGGER.log(Level.INFO, "Persistent IRC session {0} keeps running without a browser", reconnectKey);
    }

    private String getReconnectKey() {
        HttpSession hs = getHttpSession();
        if (hs == null) {
            return null;
        }
        try {
            String connectionId = getConnectionId();
            if (INVALID_CONNECTION_ID.equals(connectionId)) {
                return null;
            }
            return connectionId == null ? hs.getId() : hs.getId() + "::" + connectionId;
        } catch (IllegalStateException ex) {
            LOGGER.log(Level.FINE, "HTTP session already invalidated while getting reconnect key", ex);
            return null;
        }
    }

    private long getReconnectGraceMs() {
        HttpSession hs = getHttpSession();
        if (hs == null) {
            return DEFAULT_RECONNECT_GRACE_MS;
        }

        try {
            Object configured = hs.getAttribute("webchat_reconnect_grace_ms");
            if (configured == null) {
                return DEFAULT_RECONNECT_GRACE_MS;
            }

            long parsed = Long.parseLong(configured.toString().trim());
            return Math.max(1000L, parsed);
        } catch (IllegalStateException ex) {
            LOGGER.log(Level.FINE, "HTTP session already invalidated while getting reconnect grace", ex);
            return DEFAULT_RECONNECT_GRACE_MS;
        } catch (NumberFormatException ex) {
            LOGGER.log(Level.FINE, ex, () -> "Invalid reconnect grace value");
            return DEFAULT_RECONNECT_GRACE_MS;
        }
    }

    private boolean tryResumeReconnectContext(String reconnectKey, Session currentSession) {
        if (reconnectKey == null || reconnectKey.isBlank()) {
            return false;
        }

        ReconnectContext context = RECONNECT_CONTEXTS.get(reconnectKey);
        if (context == null) {
            return false;
        }

        synchronized (context) {
            if (context.attached && context.attachedSession != null && context.attachedSession.isOpen()) {
                if (!context.persistent) {
                    LOGGER.log(Level.FINE, "Connection {0} is already attached to an open WebSocket", reconnectKey);
                    closeQuietly(currentSession, "IRC connection is already active");
                    return true;
                }
                closeQuietly(context.attachedSession, "Session resumed in another window");
            }
            if (context.parser == null || context.ircThread == null
                    || (context.persistent && context.ircThread.getTask() != null && context.ircThread.getTask().isDone())) {
                LOGGER.log(Level.WARNING, "Reconnect context for HTTP session {0} is missing parser or thread, discarding", reconnectKey);
                RECONNECT_CONTEXTS.remove(reconnectKey, context);
                return false;
            }

            if (context.cleanupTask != null) {
                context.cleanupTask.cancel(false);
                context.cleanupTask = null;
            }

            context.attached = true;
            context.attachedSession = currentSession;
            setParser(context.parser);
            setIrcThread(context.ircThread);

            if (context.persistent) {
                context.parser.resumeClient(currentSession, !isMissedOnlyReplay());
                context.ircThread.setSession(currentSession);
            } else {
                context.ircThread.setSession(currentSession);
                context.parser.sendText("NOTICE AUTH *** (jwebirc) WebSocket reconnected. Continuing existing IRC session.\n", currentSession, "chat", "");
            }
        }

        LOGGER.log(Level.INFO, "Reattached existing IRC session for HTTP session {0}", reconnectKey);
        return true;
    }

    private void closeQuietly(Session other, String reason) {
        try {
            other.close(new CloseReason(CloseReason.CloseCodes.NORMAL_CLOSURE, reason));
        } catch (IOException ex) {
            LOGGER.log(Level.FINE, "Could not close replaced browser session", ex);
        }
    }

    private void registerReconnectContext() {
        String reconnectKey = getReconnectKey();
        if (reconnectKey == null || reconnectKey.isBlank() || getParser() == null || getIrcThread() == null) {
            return;
        }

        ReconnectContext existing = RECONNECT_CONTEXTS.get(reconnectKey);
        if (existing != null) {
            synchronized (existing) {
                if (existing.attached && existing.attachedSession != null && existing.attachedSession.isOpen()) {
                    LOGGER.log(Level.FINE, "Reconnect context for HTTP session {0} already attached to an open session, not overwriting", reconnectKey);
                    return;
                }
            }
        }

        boolean persistent = isPersistentSession();
        ReconnectContext context = new ReconnectContext(reconnectKey, getParser(), getIrcThread(), persistent);
        if (persistent) {
            context.attached = true;
            context.attachedSession = getSession();
        }
        RECONNECT_CONTEXTS.put(reconnectKey, context);
    }

    private void scheduleReconnectCleanup(String reasonPrefix) {
        if (isPersistentSession()) {
            detachPersistent();
            return;
        }

        String reconnectKey = getReconnectKey();
        if (reconnectKey == null || reconnectKey.isBlank() || getParser() == null) {
            cleanupResources();
            return;
        }

        Session closingSession = getSession();
        ReconnectContext existing = RECONNECT_CONTEXTS.get(reconnectKey);
        if (existing != null) {
            synchronized (existing) {
                if (existing.attached && existing.attachedSession != null && existing.attachedSession != closingSession) {
                    LOGGER.log(Level.FINE, "Reconnect context for HTTP session {0} is attached to another session, skipping cleanup scheduling", reconnectKey);
                    return;
                }
            }
        }

        registerReconnectContext();
        ReconnectContext context = RECONNECT_CONTEXTS.get(reconnectKey);
        if (context == null) {
            cleanupResources();
            return;
        }

        synchronized (context) {
            if (context.attached && context.attachedSession != null && context.attachedSession != closingSession) {
                LOGGER.log(Level.FINE, "Reconnect context for HTTP session {0} was attached to another session while scheduling cleanup, skipping", reconnectKey);
                return;
            }
            context.attached = false;
            context.attachedSession = null;
            if (context.cleanupTask != null) {
                context.cleanupTask.cancel(false);
            }

            long graceMs = getReconnectGraceMs();
            context.cleanupTask = getReconnectScheduler().schedule(() -> {
                ReconnectContext latest = RECONNECT_CONTEXTS.get(context.key);
                if (latest != context) {
                    return;
                }

                synchronized (context) {
                    if (context.attached && context.attachedSession != null && context.attachedSession.isOpen()) {
                        LOGGER.log(Level.FINE, "Reconnect context for HTTP session {0} is attached to an open session, aborting cleanup", reconnectKey);
                        return;
                    }
                    try {
                        if (context.parser != null) {
                            context.parser.logout(reasonPrefix + "Reconnect timeout");
                        }
                    } catch (Exception ex) {
                        LOGGER.log(Level.WARNING, "Error while closing expired reconnect context", ex);
                    } finally {
                        RECONNECT_CONTEXTS.remove(context.key, context);
                        releaseConnection(context.key);
                    }
                }
            }, graceMs, TimeUnit.MILLISECONDS);

            LOGGER.log(Level.INFO, "Scheduled reconnect grace window ({0} ms) for HTTP session {1}", new Object[]{graceMs, reconnectKey});
        }
    }

    private String parseIpv6(String ip) {
        try {
            IPAddressString str = new IPAddressString(ip);
            IPAddress addr = str.toAddress();
            // Return full canonical string for IPv6 without compression
            // Example: 2001:0db8:0000:0000:0000:0000:0000:0001
            if (addr.isIPv6()) {
                return addr.toIPv6().toFullString();
            } else {
                return addr.toCanonicalString();
            }
        } catch (AddressStringException e) {
            // If parsing fails, return original string
            Logger.getLogger(Webchat.class.getName()).log(Level.WARNING, "Failed to parse IP address: {0} - {1}", new Object[]{ip, e.getMessage()});
        }
        return ip;
    }

    /**
     * Handle Pong messages (response to Ping)
     *
     * @param pongMessage The pong message
     * @param session The session
     */
    @OnMessage
    public void onPong(PongMessage pongMessage, Session session) {
        Logger.getLogger(Webchat.class.getName()).log(Level.FINE, "Pong received from session: " + session.getId());
    }
    
    /**
     * Parses a mesage
     *
     * @param message The message
     */
    @OnMessage
    public void onMessage(String message) {
        try {
            if (getParser() == null) {
                Logger.getLogger(Webchat.class.getName()).log(Level.WARNING, "Parser is null, cannot process message");
                return;
            }
            
            var json = Json.createReader(new StringReader(message)).readObject();
            var text = json.getString("message");
            if (text.startsWith("/")) {
                text = text.substring(1);
            } else {
                getParser().sendText("Message must starts with /\n", getSession(), "chat", "");
                return;
            }
            var args = new String[2];
            if (text.contains(" ")) {
                args = text.split(" ", 2);
            } else {
                args[0] = text;
                args[1] = "";
            }
            
            // Only convert to uppercase if not a message tag (IRCv3)
            // Message tags start with @ and are case-sensitive
            if (!args[0].startsWith("@")) {
                args[0] = args[0].toUpperCase();
            }
            getParser().submitMessage("%s %s", args[0], args[1]);
        } catch (Exception e) {
            Logger.getLogger(Webchat.class.getName()).log(Level.SEVERE, "Error processing message", e);
        }
    }

    /**
     * Close a session
     *
     * @param session The session
     * @throws IOException
     */
    @OnClose
    public synchronized void onClose(Session session, CloseReason closeReason) {
        if (!isPersistentSession() && closeReason != null) {
            CloseReason.CloseCode code = closeReason.getCloseCode();
            if (code == CloseReason.CloseCodes.NORMAL_CLOSURE || code == CloseReason.CloseCodes.GOING_AWAY) {
                cleanupResources();
                return;
            }
        }
        scheduleReconnectCleanup("Page closed: ");
    }

    /**
     * Send an error
     *
     * @param session The session
     * @param throwable The throwable
     */
    @OnError
    public synchronized void onError(Session session, Throwable throwable) {
        LOGGER.log(Level.SEVERE, "WebSocket error occurred", throwable);
        scheduleReconnectCleanup("Error: ");
    }
    
    /**
     * Cleanup all resources (parser, threads, sockets) - thread-safe
     */
    private synchronized void cleanupResources() {
        String reconnectKey = getReconnectKey();
        if (reconnectKey != null && !reconnectKey.isBlank()) {
            Session closingSession = getSession();
            ReconnectContext context = RECONNECT_CONTEXTS.get(reconnectKey);
            if (context != null) {
                synchronized (context) {
                    if (context.attached && context.attachedSession != null && context.attachedSession != closingSession) {
                        LOGGER.log(Level.FINE, "Reconnect context for HTTP session {0} is attached to another session, skipping cleanup", reconnectKey);
                        return;
                    }
                }
            }
            RECONNECT_CONTEXTS.remove(reconnectKey);
            releaseConnection(reconnectKey);
        }

        try {
            if (parser != null) {
                try {
                    parser.closeConnection();
                } catch (Exception e) {
                    LOGGER.log(Level.WARNING, "Error closing parser connection", e);
                }
            }
        } finally {
            // Set to null only after closing
            parser = null;
            ircThread = null;
        }
    }

    /**
     * @return the httpSession
     */
    protected HttpSession getHttpSession() {
        return httpSession;
    }

    /**
     * @param httpSession the httpSession to set
     */
    protected void setHttpSession(HttpSession httpSession) {
        this.httpSession = httpSession;
    }

    /**
     * @return the session
     */
    protected Session getSession() {
        return session;
    }

    /**
     * @param session the session to set
     */
    protected void setSession(Session session) {
        this.session = session;
    }

    /**
     * Chat
     */
    public static class ChatHandshake extends ServerEndpointConfig.Configurator {

        /**
         *
         * @param sec
         * @param req
         * @param response
         */
        @Override
        public void modifyHandshake(ServerEndpointConfig sec, HandshakeRequest req, HandshakeResponse response) {
            var request = getField(req, HttpServletRequest.class);
            sec.getUserProperties().put("jwebirc.persistentOriginAllowed",
                    request != null && request.isSecure()
                    && PersistentAccounts.sameOrigin(request.getHeader("Origin"), request.getScheme(),
                            request.getServerName(), request.getServerPort()));
            if (request == null) {
                LOGGER.log(Level.WARNING, "Unable to inspect WebSocket handshake request");
                return;
            }
            Enumeration<String> headerNames = request.getHeaderNames();
            while (headerNames.hasMoreElements()) {
                String key = headerNames.nextElement();
                var value = request.getHeader(key);
                sec.getUserProperties().put(key.toLowerCase(), value);
            }
            sec.getUserProperties().put("ip", request.getRemoteAddr()); // lower-case!
            var httpSession = (HttpSession) request.getSession(false);
            sec.getUserProperties().put(HttpSession.class.getName(), httpSession);
        }

        //hacking reflector to expose fields...
        @SuppressWarnings({"unchecked", "deprecation"})
        private static < I, F> F getField(I instance, Class< F> fieldType) {
            try {
                for (var type = instance.getClass(); type != Object.class; type = type.getSuperclass()) {
                    for (var field : type.getDeclaredFields()) {
                        if (fieldType.isAssignableFrom(field.getType())) {
                            F result = tryGetFieldValue(field, instance);
                            if (result != null) {
                                return result;
                            }
                        }
                    }
                }
            } catch (IllegalArgumentException | SecurityException e) {
                // Unable to access fields
            }
            return null;
        }
        
        @SuppressWarnings({"unchecked", "deprecation", "java:S3011"}) // S3011: Reflection should not be used to increase accessibility of classes, methods, or fields - Required for WebSocket handshake access
        private static <I, F> F tryGetFieldValue(java.lang.reflect.Field field, I instance) {
            try {
                field.setAccessible(true);
                return (F) field.get(instance);
            } catch (SecurityException | IllegalAccessException e) {
                // Continue to next field if security manager prevents access
                return null;
            }
        }

    }

    /**
     * @return the cat
     */
    public String getCat() {
        return cat;
    }

    /**
     * @param cat the cat to set
     */
    public void setCat(String cat) {
        this.cat = cat;
    }

    /**
     * @return the map
     */
    public Map<String, List<String>> getMap() {
        return map;
    }

    /**
     * @param map the map to set
     */
    public void setMap(Map<String, List<String>> map) {
        this.map = map;
    }

    /**
     * @return the parser
     */
    public IrcParser getParser() {
        return parser;
    }

    /**
     * @param parser the parser to set
     */
    public void setParser(IrcParser parser) {
        this.parser = parser;
    }

    /**
     * @return the ircThread
     */
    public IrcThread getIrcThread() {
        return ircThread;
    }

    /**
     * @param ircThread the ircThread to set
     */
    public void setIrcThread(IrcThread ircThread) {
        this.ircThread = ircThread;
    }
}
