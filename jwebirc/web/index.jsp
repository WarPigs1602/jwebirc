<%-- 
    Document   : webchat
    Created on : 17.08.2024, 13:27:04
    Author     : Andreas Pschorn
--%>

<%@page import="java.util.ArrayList"%>
<%@page import="jakarta.servlet.http.Cookie"%>
<%@page import = "net.midiandmore.jwebirc.*" %>
<%@page contentType="text/html" pageEncoding="UTF-8" trimDirectiveWhitespaces="true"%>
<%@include file="init.jsp"%>
<%
    int nickMaxLength = 15;
    try {
        nickMaxLength = Math.max(1, Integer.parseInt(webchatNickLength));
    } catch (NumberFormatException ex) {
        nickMaxLength = 15;
    }
    int maxConnections = 3;
    try {
        maxConnections = Math.max(1, Math.min(10, Integer.parseInt(maxServerConnections.trim())));
    } catch (NumberFormatException ex) {
        application.log("Invalid jwebirc.maxConnections value; using 3.", ex);
    }
    int maxSavedServers = 10;
    try {
        maxSavedServers = Math.max(1, Math.min(100, Integer.parseInt(maxSavedServersConfig.trim())));
    } catch (NumberFormatException ex) {
        application.log("Invalid jwebirc.maxSavedServers value; using 10.", ex);
    }
    List<String[]> serverProfiles = new ArrayList<>();
    for (String profileValue : configuredServerProfiles.split(";")) {
        String[] parts = profileValue.trim().split("\\|", -1);
        if (parts.length != 5 || !parts[0].matches("[A-Za-z0-9_-]{1,32}")
                || "default".equals(parts[0]) || "custom".equals(parts[0])) {
            if (!profileValue.isBlank()) {
                application.log("Ignoring invalid jwebirc.serverProfiles entry.");
            }
            continue;
        }
        try {
            CustomIrcServer profileServer = new CustomIrcServer(parts[2], parts[3], "true".equalsIgnoreCase(parts[4]));
            String profileLabel = parts[1].replaceAll("[^\\p{L}\\p{N} ._-]", "").trim();
            if (profileLabel.isEmpty()) {
                throw new IllegalArgumentException("Profile name is empty");
            }
            serverProfiles.add(new String[] { parts[0], profileLabel, profileServer.host(),
                String.valueOf(profileServer.port()), String.valueOf(profileServer.tls()) });
        } catch (IllegalArgumentException ex) {
            application.log("Ignoring invalid jwebirc.serverProfiles entry.", ex);
        }
    }
    var serverProfilesJsonBuilder = jakarta.json.Json.createArrayBuilder()
            .add(jakarta.json.Json.createObjectBuilder().add("id", "default")
                    .add("label", ircNetworkName).add("host", webchatHost)
                    .add("port", webchatPort).add("tls", "true".equalsIgnoreCase(webchatSsl.trim())));
    for (String[] profile : serverProfiles) {
        serverProfilesJsonBuilder.add(jakarta.json.Json.createObjectBuilder()
                .add("id", profile[0]).add("label", profile[1]).add("host", profile[2])
                .add("port", profile[3]).add("tls", Boolean.parseBoolean(profile[4])));
    }
    String serverProfilesJson = serverProfilesJsonBuilder.build().toString();

    // Persist UI language in session (supports en/de/fr/it/es/sv/pt/tr/nl)
    String uiLang = (String) session.getAttribute("ui_lang");
    String langParam = request.getParameter("lang");
    if (langParam != null) {
        String lower = langParam.toLowerCase();
        if ("en".equals(lower) || "de".equals(lower) || "fr".equals(lower) || "it".equals(lower) || "es".equals(lower) || "sv".equals(lower) || "pt".equals(lower) || "tr".equals(lower) || "nl".equals(lower)) {
            uiLang = lower;
        }
    }
    if (uiLang == null) {
        String browserLang = request.getLocale() != null ? request.getLocale().getLanguage() : "en";
        uiLang = browserLang;
        if (!"en".equals(uiLang) && !"de".equals(uiLang) && !"fr".equals(uiLang) && !"it".equals(uiLang) && !"es".equals(uiLang) && !"sv".equals(uiLang) && !"pt".equals(uiLang) && !"tr".equals(uiLang) && !"nl".equals(uiLang)) {
            uiLang = "en";
        }
    }
    session.setAttribute("ui_lang", uiLang);
    request.setAttribute("ui_lang", uiLang);

    boolean persistentConnectionAvailable = webchatPersistentConnection != null
            && "true".equalsIgnoreCase(webchatPersistentConnection.trim());
    PersistentAccounts persistentAccounts = null;
    if (persistentConnectionAvailable) {
        synchronized (application) {
            persistentAccounts = (PersistentAccounts) application.getAttribute("jwebirc.persistentAccounts");
            if (persistentAccounts == null) {
                try {
                    persistentAccounts = new PersistentAccounts(webchatPersistentAccounts);
                    application.setAttribute("jwebirc.persistentAccounts", persistentAccounts);
                    if (persistentAccounts.isEmpty()) {
                        application.log("Persistent mode is disabled: no privileged accounts are configured.");
                    }
                } catch (IllegalArgumentException ex) {
                    application.log("Invalid persistent account configuration; persistent mode is disabled.", ex);
                }
            }
        }
        if (persistentAccounts == null || persistentAccounts.isEmpty()) {
            persistentConnectionAvailable = false;
        }
    }
    boolean serviceLoginActive = "true".equalsIgnoreCase(serviceLoginEnabled.trim());
    boolean accountLoginAvailable = serviceLoginActive || (saslEnabled != null && saslEnabled.equalsIgnoreCase("true"));
    var nick = (String) session.getAttribute("nick");
    session.setAttribute("webchat_session_timout", webchatSessionTimeout);
    session.setAttribute("webchat_reconnect_grace_ms", webchatReconnectGraceMs);
    session.setAttribute("webchat_host", webchatHost);
    session.setAttribute("webchat_bind", webchatBind);
    session.setAttribute("webchat_bind_ipv6", webchatBindIpv6);
    session.setAttribute("webchat_port", webchatPort);
    session.setAttribute("webchat_ssl", webchatSsl);
    session.setAttribute("irc_websocket_url", ircWebSocketUrl);
    session.setAttribute("irc_websocket_origin", ircWebSocketOrigin);
    session.setAttribute("webchat_server_password", webchatServerPassword);
    session.setAttribute("webchat_ident", webchatIdent);
    session.setAttribute("webchat_user", webchatUser);
    session.setAttribute("webchat_password", webchatPassword);
    session.setAttribute("webchat_realname", webchatRealname);
    session.setAttribute("webchat_nick_length", String.valueOf(nickMaxLength));
    session.setAttribute("webchat_name", webchatName);
    session.setAttribute("webchat_title", webchatTitle);
    session.setAttribute("irc_network_name", ircNetworkName);
    session.setAttribute("irc_network_description", ircNetworkDescription);
    session.setAttribute("irc_network_keywords", ircNetworkKeywords);
    session.setAttribute("webchat_mode", webircMode);
    session.setAttribute("webchat_cgi", webircCgi);
    session.setAttribute("hmac_temporal", hmacTemporal);
    session.setAttribute("webirc_include_secure", webircIncludeSecure);
    session.setAttribute("sasl_enabled", saslEnabled);
    session.setAttribute("chatnapping_enabled", chatnappingEnabled);
    session.setAttribute("chatnapping_allowed_domains", chatnappingAllowedDomains);
    session.setAttribute("chatnapping_default_nick", chatnappingDefaultNick);
    session.setAttribute("chatnapping_default_channel", chatnappingDefaultChannel);
    session.setAttribute("hostname", request.getRemoteHost());
    session.setAttribute("ip", request.getRemoteAddr());
    session.setAttribute("forwarded_for_header", forwardedForHeader);
    session.setAttribute("forwarded_for_ips", forwardedForIps);
    session.setAttribute("jwebirc_max_connections", maxConnections);
    String captchaError = null;
    String persistentError = null;
    String serverError = null;
    String connectionId = request.getParameter("connectionId");
    boolean multiConnection = connectionId != null && !connectionId.isBlank();
    boolean invalidConnectionIdentity = false;
    String connectionScope = "";
    if (multiConnection) {
        try {
            if (!java.util.UUID.fromString(connectionId).toString().equalsIgnoreCase(connectionId)) {
                throw new IllegalArgumentException("Invalid connection identifier");
            }
            connectionScope = "jwebirc.connection." + connectionId + ".";
        } catch (IllegalArgumentException ex) {
            serverError = uiLang.equals("de") ? "Ungültige Verbindungskennung." : "Invalid connection identifier.";
            invalidConnectionIdentity = true;
            connectionId = null;
            multiConnection = false;
        }
    }
    String userFontSize = "14";
    String userHue = "0";
    var paramC = request.getParameter("channels");
    var paramN = request.getParameter("name");
    if (paramC == null) {
        paramC = "";
    } else if (!paramC.startsWith("#") && !paramC.startsWith("&")) {
        paramC = "#" + paramC;
    }
    if (paramN == null) {
        paramN = "";
    } else {
        // Replace placeholders with random digits (0-9)
        // Supports: * for random digit
        while (paramN.contains("*")) {
            paramN = paramN.replaceFirst("\\*", String.valueOf((int) (Math.random() * 10)));
        }
    }
    var paramConnect = request.getParameter("connect");
    if (invalidConnectionIdentity) {
        paramConnect = null;
    }
    boolean connectSubmitted = paramConnect != null;
    boolean persistentRequested = "true".equals(request.getParameter("persistentConnection"));
    boolean customServerAvailable = "true".equalsIgnoreCase(customServersEnabled.trim());
    boolean customServerRequested = "true".equals(request.getParameter("customServer"));
    CustomIrcServer selectedServer = null;
    if (paramConnect != null) {
        // CAPTCHA Validation
        if (captchaEnabled != null && captchaEnabled.equalsIgnoreCase("true")) {
            String captchaToken = request.getParameter("captchaToken");
            String multiBatchId = request.getParameter("multiBatchId");
            String multiBatchConnections = request.getParameter("multiBatchConnections");
            int multiBatchSize = 1;
            try {
                multiBatchSize = Integer.parseInt(request.getParameter("multiBatchSize"));
            } catch (NumberFormatException ignored) {
                multiBatchSize = 1;
            }
            String remoteIp = request.getRemoteAddr();
            
            // Get forwarded IP if applicable
            String forwardedFor = request.getHeader(forwardedForHeader);
            if (forwardedFor != null && !forwardedFor.isEmpty() && forwardedForIps.contains(remoteIp)) {
                remoteIp = forwardedFor.split(",")[0].trim();
            }

            CaptchaValidator.CaptchaType cType = CaptchaValidator.CaptchaType.NONE;
            String siteKey = "";
            String secretKey = "";
            String projectId = "";
            double minScore = 0.5;
            
            // Determine CAPTCHA type and keys
            if (captchaType != null) {
                switch (captchaType.toUpperCase()) {
                    case "TURNSTILE":
                        cType = CaptchaValidator.CaptchaType.TURNSTILE;
                        secretKey = turnstileSecretKey;
                        break;
                    case "RECAPTCHA_V2":
                        cType = CaptchaValidator.CaptchaType.RECAPTCHA_V2;
                        secretKey = recaptchaV2SecretKey;
                        break;
                    case "RECAPTCHA_V3":
                        cType = CaptchaValidator.CaptchaType.RECAPTCHA_V3;
                        secretKey = recaptchaV3SecretKey;
                        minScore = Double.parseDouble(recaptchaV3MinScore);
                        break;
                    case "RECAPTCHA_ENTERPRISE":
                        cType = CaptchaValidator.CaptchaType.RECAPTCHA_ENTERPRISE;
                        projectId = recaptchaEnterpriseProjectId;
                        siteKey = recaptchaEnterpriseSiteKey;
                        secretKey = recaptchaEnterpriseApiKey;
                        minScore = Double.parseDouble(recaptchaEnterpriseMinScore);
                        break;
                }
            }
            
            // A successful CAPTCHA authorizes only the remaining connection IDs in this
            // short-lived, session-bound login batch.
            boolean captchaValid = false;
            if (multiConnection && multiBatchId != null && multiBatchId.matches("[0-9a-fA-F-]{36}")) {
                synchronized (session) {
                    Object storedBatch = session.getAttribute("jwebirc.multiCaptcha.batch");
                    Object connectionValue = session.getAttribute("jwebirc.multiCaptcha.connections");
                    Object expiryValue = session.getAttribute("jwebirc.multiCaptcha.expiry");
                    if (multiBatchId.equals(storedBatch) && connectionValue instanceof java.util.Set<?> connectionIds
                            && connectionIds.contains(connectionId) && expiryValue instanceof Long expiry
                            && expiry > System.currentTimeMillis()) {
                        captchaValid = true;
                        connectionIds.remove(connectionId);
                        if (connectionIds.isEmpty()) {
                            session.removeAttribute("jwebirc.multiCaptcha.batch");
                            session.removeAttribute("jwebirc.multiCaptcha.connections");
                            session.removeAttribute("jwebirc.multiCaptcha.expiry");
                        } else {
                            session.setAttribute("jwebirc.multiCaptcha.connections", connectionIds);
                        }
                    }
                }
            }
            if (!captchaValid) {
                captchaValid = CaptchaValidator.validate(cType, captchaToken, secretKey,
                        remoteIp, projectId, siteKey, minScore);
                if (captchaValid && multiConnection && multiBatchSize > 1
                        && multiBatchSize <= maxConnections && multiBatchId != null
                        && multiBatchId.matches("[0-9a-fA-F-]{36}") && multiBatchConnections != null) {
                    java.util.Set<String> authorizedConnectionIds = new java.util.HashSet<>();
                    for (String id : multiBatchConnections.split(",")) {
                        try {
                            if (!java.util.UUID.fromString(id).toString().equalsIgnoreCase(id)) {
                                authorizedConnectionIds.clear();
                                break;
                            }
                            authorizedConnectionIds.add(id);
                        } catch (IllegalArgumentException ex) {
                            authorizedConnectionIds.clear();
                            break;
                        }
                    }
                    if (authorizedConnectionIds.size() == multiBatchSize
                            && authorizedConnectionIds.remove(connectionId)) {
                        synchronized (session) {
                            session.setAttribute("jwebirc.multiCaptcha.batch", multiBatchId);
                            session.setAttribute("jwebirc.multiCaptcha.connections", authorizedConnectionIds);
                            session.setAttribute("jwebirc.multiCaptcha.expiry", System.currentTimeMillis() + 120000L);
                        }
                    }
                }
            }
            
            if (!captchaValid) {
                captchaError = uiLang != null && uiLang.equalsIgnoreCase("de")
                    ? "CAPTCHA-Überprüfung fehlgeschlagen. Bitte erneut versuchen."
                    : "CAPTCHA verification failed. Please try again.";
            }
        }
        
        if (captchaError != null) {
            // Display error and show form again
            paramConnect = null; // Prevent connection
        }
    }

    if (paramConnect != null && customServerRequested) {
        try {
            if (!customServerAvailable || !"POST".equalsIgnoreCase(request.getMethod())) {
                throw new IllegalArgumentException("Custom servers are not available");
            }
            selectedServer = new CustomIrcServer(request.getParameter("customServerHost"),
                    request.getParameter("customServerPort"), "true".equals(request.getParameter("customServerTls")));
        } catch (IllegalArgumentException ex) {
            serverError = uiLang.equals("de")
                    ? "Ungültiger Server oder Port. Prüfe die Eingaben und versuche es erneut."
                    : "Invalid server or port. Check your input and try again.";
            paramConnect = null;
        }
    }

    String selectedServerLabel = ircNetworkName;
    String selectedServerProfile = request.getParameter("serverProfile");
    if (paramConnect != null && selectedServerProfile != null && !selectedServerProfile.isBlank()
            && !"default".equals(selectedServerProfile) && !"custom".equals(selectedServerProfile)) {
        String[] selectedProfile = null;
        for (String[] profile : serverProfiles) {
            if (profile[0].equals(selectedServerProfile)) {
                selectedProfile = profile;
                break;
            }
        }
        if (selectedProfile == null || customServerRequested) {
            serverError = uiLang.equals("de") ? "Ungültiges Serverprofil." : "Invalid server profile.";
            paramConnect = null;
        } else {
            selectedServerLabel = selectedProfile[1];
            session.setAttribute(connectionScope + "webchat_host", selectedProfile[2]);
            session.setAttribute(connectionScope + "webchat_port", selectedProfile[3]);
            session.setAttribute(connectionScope + "webchat_ssl", selectedProfile[4]);
            session.setAttribute(connectionScope + "webchat_server_password", "");
            session.setAttribute(connectionScope + "webchat_mode", "");
            session.setAttribute(connectionScope + "webchat_cgi", "");
            session.setAttribute(connectionScope + "webchat_password", "");
            session.setAttribute(connectionScope + "irc_websocket_url", "");
            session.setAttribute(connectionScope + "irc_websocket_origin", "");
        }
    }
    if (multiConnection && selectedServerProfile == null && !customServerRequested) {
        serverError = uiLang.equals("de") ? "Serverprofil fehlt." : "Server profile is missing.";
        paramConnect = null;
    }
    if (multiConnection && "custom".equals(selectedServerProfile) && !customServerRequested) {
        serverError = uiLang.equals("de") ? "Benutzerdefinierter Server fehlt." : "Custom server details are missing.";
        paramConnect = null;
    }

    if (paramConnect != null && Webchat.hasPersistentSession(session.getId())) {
        persistentError = uiLang.equals("de")
                ? "Es gibt bereits eine dauerhafte Sitzung. Öffne die Startseite erneut oder beende sie mit /quit."
                : "A persistent session is already active. Reopen the start page or end it with /quit.";
        paramConnect = null;
    } else if (paramConnect != null && multiConnection
            && Webchat.hasActiveSession(session.getId(), connectionId)) {
        serverError = uiLang.equals("de")
                ? "Diese Serververbindung ist bereits aktiv."
                : "This server connection is already active.";
        paramConnect = null;
    } else if (paramConnect != null && !multiConnection
            && Webchat.hasAnyActiveSession(session.getId())) {
        serverError = uiLang.equals("de")
                ? "Beende die bestehenden IRC-Verbindungen mit /quit oder trenne sie über die Seitenleiste, bevor du eine neue Sitzung startest."
                : "End existing IRC connections with /quit or disconnect them from the sidebar before starting another session.";
        paramConnect = null;
    } else if (paramConnect != null && persistentRequested) {
        boolean secureRequest = request.isSecure() && "POST".equalsIgnoreCase(request.getMethod())
                && PersistentAccounts.sameOrigin(request.getHeader("Origin"), request.getScheme(),
                        request.getServerName(), request.getServerPort());
        if (!persistentConnectionAvailable || !secureRequest
                || !persistentAccounts.authenticate(request.getParameter("persistentUsername"),
                        request.getParameter("persistentPassword"))) {
            persistentError = uiLang.equals("de")
                    ? "Dauerhafte Verbindung nicht möglich. Prüfe HTTPS und die Zugangsdaten."
                    : "Persistent connection unavailable. Check HTTPS and your credentials.";
            paramConnect = null;
        } else {
            request.changeSessionId();
        }
    }
    
    // Retrieve user preferences from cookies for error page styling (compatible without lambdas)
    String fontSizeCookie = null;
    String hueCookie = null;
    var cookies = request.getCookies();
    if (cookies != null) {
        for (jakarta.servlet.http.Cookie c : cookies) {
            if ("jwebirc_fontSize".equals(c.getName())) {
                fontSizeCookie = c.getValue();
            }
            if ("jwebirc_hue".equals(c.getName())) {
                hueCookie = c.getValue();
            }
        }
    }
    
    if (fontSizeCookie != null) userFontSize = fontSizeCookie;
    if (hueCookie != null) userHue = hueCookie;

    boolean resumePersistent = !connectSubmitted && persistentConnectionAvailable
            && "true".equalsIgnoreCase(String.valueOf(session.getAttribute("webchat_persistent_connection")))
            && Webchat.hasPersistentSession(session.getId());
    boolean persistentConnectionEnabled = resumePersistent;
    
    if (paramConnect != null || resumePersistent) {
        var paramNick = "";
        var paramChannel = "";
        if (resumePersistent) {
            String storedNick = (String) session.getAttribute("param-nick");
            String storedChannel = (String) session.getAttribute("param-channel");
            paramNick = storedNick != null ? storedNick : "";
            paramChannel = storedChannel != null ? storedChannel : "";
        } else {
        session.setAttribute(connectionScope + "custom_irc_server", Boolean.toString(selectedServer != null));
        session.setAttribute(connectionScope + "server_label",
                selectedServer != null ? selectedServer.host() + ":" + selectedServer.port() : selectedServerLabel);
        session.setAttribute(connectionScope + "server_profile", selectedServerProfile != null ? selectedServerProfile : "default");
        if (selectedServer != null) {
            session.setAttribute(connectionScope + "custom_irc_host", selectedServer.host());
            session.setAttribute(connectionScope + "custom_irc_port", selectedServer.port());
            session.setAttribute(connectionScope + "custom_irc_tls", selectedServer.tls());
            session.setAttribute(connectionScope + "webchat_server_password", "");
        } else {
            session.removeAttribute(connectionScope + "custom_irc_host");
            session.removeAttribute(connectionScope + "custom_irc_port");
            session.removeAttribute(connectionScope + "custom_irc_tls");
        }
        paramNick = request.getParameter("nick");
        if (paramNick == null) {
            paramNick = request.getParameter("name");
        }
        if (paramNick == null) {
            paramNick = "";
        }
        if (paramNick.length() > nickMaxLength) {
            paramNick = paramNick.substring(0, nickMaxLength);
        }
        session.setAttribute(connectionScope + "param-nick", paramNick);
        paramChannel = request.getParameter("channel");
        if (paramChannel == null) {
            paramChannel = request.getParameter("channels");
        }
        if (paramChannel == null) {
            paramChannel = "";
        } else {
            paramChannel = paramChannel.replace("#", "");
        }
        if (paramChannel.length() > 200) {
            paramChannel = paramChannel.substring(0, 199);
        }
        session.setAttribute(connectionScope + "param-channel", paramChannel);
        
        // Handle SASL parameters
        var paramUseSasl = request.getParameter("useSasl");
        var paramSaslUsername = request.getParameter("saslUsername");
        var paramSaslPassword = request.getParameter("saslPassword");
        persistentConnectionEnabled = persistentRequested;
        String configuredSaslMechanism = saslMechanism != null ? saslMechanism.trim() : "PLAIN";
        String paramSaslMechanism = request.getParameter("saslMechanism");
        if (paramSaslMechanism != null && !paramSaslMechanism.isBlank()) {
            configuredSaslMechanism = paramSaslMechanism.trim();
        }
        if (!"PLAIN".equalsIgnoreCase(configuredSaslMechanism)
                && !"SCRAM-SHA-256".equalsIgnoreCase(configuredSaslMechanism)
                && !"SCRAM-SHA-512".equalsIgnoreCase(configuredSaslMechanism)) {
            configuredSaslMechanism = "PLAIN";
        }
        
        if (!resumePersistent) {
            session.setAttribute("webchat_persistent_connection", Boolean.toString(persistentConnectionEnabled));
        }
        if (!resumePersistent && serviceLoginActive) {
            // Services login replaces SASL
            boolean useServiceLogin = "true".equals(paramUseSasl);
            session.setAttribute(connectionScope + "use_sasl", "false");
            session.setAttribute(connectionScope + "sasl_username", "");
            session.setAttribute(connectionScope + "sasl_password", "");
            session.setAttribute(connectionScope + "sasl_mechanism", configuredSaslMechanism);
            session.setAttribute(connectionScope + "use_service_login", Boolean.toString(useServiceLogin));
            session.setAttribute(connectionScope + "service_login_account",
                    useServiceLogin && paramSaslUsername != null ? paramSaslUsername : "");
            session.setAttribute(connectionScope + "service_login_password",
                    useServiceLogin && paramSaslPassword != null ? paramSaslPassword : "");
        } else if (!resumePersistent && paramUseSasl != null && paramUseSasl.equals("true")) {
            if (paramSaslUsername != null && !paramSaslUsername.isBlank()) {
                session.setAttribute(connectionScope + "sasl_username", paramSaslUsername);
            } else {
                session.setAttribute(connectionScope + "sasl_username", "");
            }
            if (paramSaslPassword != null && !paramSaslPassword.isBlank()) {
                session.setAttribute(connectionScope + "sasl_password", paramSaslPassword);
            } else {
                session.setAttribute(connectionScope + "sasl_password", "");
            }
            session.setAttribute(connectionScope + "sasl_mechanism", configuredSaslMechanism);
            session.setAttribute(connectionScope + "use_sasl", "true");
        } else if (!resumePersistent) {
            session.setAttribute(connectionScope + "use_sasl", "false");
            session.setAttribute(connectionScope + "sasl_username", "");
            session.setAttribute(connectionScope + "sasl_password", "");
            session.setAttribute(connectionScope + "sasl_mechanism", configuredSaslMechanism);
        }
        if (persistentConnectionEnabled && !resumePersistent) {
            session.setAttribute("webchat_original_session_timeout", session.getMaxInactiveInterval());
            session.setMaxInactiveInterval(-1);
            var cookieConfig = application.getSessionCookieConfig();
            String cookieName = cookieConfig.getName();
            if (cookieName == null || cookieName.isBlank()) {
                cookieName = "JSESSIONID";
            }
            Cookie persistentSessionCookie = new Cookie(cookieName, session.getId());
            String cookiePath = cookieConfig.getPath();
            if (cookiePath == null || cookiePath.isBlank()) {
                cookiePath = request.getContextPath().isEmpty() ? "/" : request.getContextPath();
            }
            persistentSessionCookie.setPath(cookiePath);
            if (cookieConfig.getDomain() != null && !cookieConfig.getDomain().isBlank()) {
                persistentSessionCookie.setDomain(cookieConfig.getDomain());
            }
            persistentSessionCookie.setHttpOnly(true);
            persistentSessionCookie.setSecure(true);
            persistentSessionCookie.setMaxAge(Integer.MAX_VALUE);
            response.addCookie(persistentSessionCookie);
        }
        }
%>
<jsp:include page="header-webchat.jsp"/>

    <div class="chat-container">
    <aside class="sidebar_frame" id="sidebar_window" aria-label="Sidebar Navigation">
        <div class="sidebar-brand"></div>
        <div class="sidebar-tabs" id="sidebar_tabs"></div>
        <div class="sidebar-actions" id="sidebar_actions"></div>
    </aside>
    <!-- Navigation Bar - Modern Design -->
    <nav class="top_frame" id="nav_window" role="navigation" aria-label="Channel Navigation">
        <div class="nav-container">
            <!-- Brand Section -->
            <div class="nav-brand">
                <div class="nav-brand-icon">
                    <i class="fas fa-comment-dots"></i>
                </div>
                <div class="nav-brand-text">
                    <span class="nav-brand-title">jWebIRC 3</span>
                    <% if ("true".equals(session.getAttribute(connectionScope + "custom_irc_server"))) { %>
                    <span class="nav-brand-subtitle"><%= session.getAttribute(connectionScope + "custom_irc_host") %>:<%= session.getAttribute(connectionScope + "custom_irc_port") %></span>
                    <% } else if (multiConnection) { %>
                    <span class="nav-brand-subtitle"><%= session.getAttribute(connectionScope + "server_label") %></span>
                    <% } else { %>
                    <span class="nav-brand-subtitle" data-i18n="nav.channels">Channels</span>
                    <% } %>
                </div>
            </div>
            
            <!-- Tabs Section -->
            <div class="nav-tabs-wrapper">
                <button class="nav-scroll-btn nav-scroll-left" id="navScrollLeft" aria-label="Scroll left" title="Scroll left">
                    <i class="fas fa-chevron-left"></i>
                </button>
                <div class="nav-tabs" id="nav_tabs"></div>
                <button class="nav-scroll-btn nav-scroll-right" id="navScrollRight" aria-label="Scroll right" title="Scroll right">
                    <i class="fas fa-chevron-right"></i>
                </button>
            </div>
            
            <!-- Actions Section -->
            <div class="nav-actions">
                <button class="nav-action-btn" id="navNotifications" title="Notifications" aria-label="Notifications" data-i18n-title="nav.notifications" data-i18n-aria-label="nav.notifications">
                    <i class="fas fa-bell"></i>
                    <span class="nav-badge" id="notificationBadge" style="display: none;">0</span>
                </button>
                <button class="nav-action-btn lang-btn" id="navLanguageToggle" aria-haspopup="true" aria-controls="navLanguageMenu" aria-expanded="false" title="Language" data-i18n-title="lang.menu">
                    <i class="fas fa-language"></i>
                    <span id="navLanguageLabel"><%= uiLang.toUpperCase() %></span>
                </button>
                <div class="nav-dropdown" id="navLanguageMenu" role="menu">
                    <div class="nav-dropdown-header">
                        <i class="fas fa-language"></i>
                        <span data-i18n="lang.menu">Language</span>
                    </div>
                    <button type="button" class="nav-dropdown-item lang-option" data-lang="en" data-i18n="lang.english">English</button>
                    <button type="button" class="nav-dropdown-item lang-option" data-lang="de" data-i18n="lang.german">Deutsch</button>
                    <button type="button" class="nav-dropdown-item lang-option" data-lang="fr" data-i18n="lang.french">Français</button>
                    <button type="button" class="nav-dropdown-item lang-option" data-lang="it" data-i18n="lang.italian">Italiano</button>
                    <button type="button" class="nav-dropdown-item lang-option" data-lang="es" data-i18n="lang.spanish">Español</button>
                    <button type="button" class="nav-dropdown-item lang-option" data-lang="sv" data-i18n="lang.swedish">Svenska</button>
                    <button type="button" class="nav-dropdown-item lang-option" data-lang="pt" data-i18n="lang.portuguese">Português</button>
                    <button type="button" class="nav-dropdown-item lang-option" data-lang="tr" data-i18n="lang.turkish">Türkçe</button>
                    <button type="button" class="nav-dropdown-item lang-option" data-lang="nl" data-i18n="lang.dutch">Nederlands</button>
                </div>
                <button class="nav-action-btn" id="navOptionsToggle" aria-haspopup="true" aria-controls="navOptionsMenu" aria-expanded="false" title="Settings" data-i18n-title="nav.settings">
                    <i class="fas fa-cog"></i>
                </button>
                
                <!-- Options Dropdown -->
                <div class="nav-dropdown" id="navOptionsMenu" role="menu">
                    <div class="nav-dropdown-header">
                        <i class="fas fa-sliders-h"></i>
                        <span data-i18n="nav.viewOptions">View Options</span>
                    </div>
                    <div class="nav-dropdown-content">
                        <label class="nav-dropdown-item" for="optHideTopic">
                            <div class="nav-dropdown-item-left">
                                <i class="fas fa-eye-slash"></i>
                                <span data-i18n="nav.hideTopic">Hide Topic</span>
                            </div>
                            <input type="checkbox" id="optHideTopic" class="nav-toggle">
                        </label>
                        <label class="nav-dropdown-item" for="optHideNicklist">
                            <div class="nav-dropdown-item-left">
                                <i class="fas fa-users"></i>
                                <span data-i18n="nav.hideNicklist">Hide Nicklist</span>
                            </div>
                            <input type="checkbox" id="optHideNicklist" class="nav-toggle">
                        </label>
                        <div class="nav-dropdown-divider"></div>
                        <label class="nav-dropdown-item" for="optNotifications">
                            <div class="nav-dropdown-item-left">
                                <i class="fas fa-bell"></i>
                                <span data-i18n="nav.browserNotifications">Browser Notifications</span>
                            </div>
                            <input type="checkbox" id="optNotifications" class="nav-toggle" checked>
                        </label>
                        <label class="nav-dropdown-item" for="optNotificationSound">
                            <div class="nav-dropdown-item-left">
                                <i class="fas fa-volume-up"></i>
                                <span data-i18n="nav.notificationSound">Notification Sound</span>
                            </div>
                            <input type="checkbox" id="optNotificationSound" class="nav-toggle" checked>
                        </label>
                        <div class="nav-dropdown-divider"></div>
                        <div class="nav-dropdown-item slider-item">
                            <div class="nav-dropdown-item-header">
                                <i class="fas fa-text-height"></i>
                                <span data-i18n="nav.fontSize">Font Size</span>
                                <span class="nav-slider-value" id="fontSizeValue">14px</span>
                            </div>
                            <div class="nav-slider-wrapper">
                                <input type="range" id="optFontSize" min="12" max="18" step="1" value="14" class="nav-range-slider">
                                <div class="nav-slider-track"></div>
                            </div>
                        </div>
                        <div class="nav-dropdown-divider"></div>
                        <div class="nav-dropdown-item slider-item">
                            <div class="nav-dropdown-item-header">
                                <i class="fas fa-palette"></i>
                                <span data-i18n="nav.hue">Hue</span>
                                <span class="nav-slider-value" id="hueValue">0°</span>
                            </div>
                            <div class="nav-slider-wrapper">
                                <input type="range" id="optHue" min="0" max="360" step="1" value="0" class="nav-range-slider hue-slider">
                                <div class="nav-slider-track hue-track"></div>
                            </div>
                        </div>
                        <div class="nav-dropdown-divider"></div>
                        <label class="nav-dropdown-item" for="optEnableSidebar">
                            <div class="nav-dropdown-item-left">
                                <i class="fas fa-columns"></i>
                                <span data-i18n="nav.enableSidebar">Sidebar</span>
                            </div>
                            <input type="checkbox" id="optEnableSidebar" class="nav-toggle">
                        </label>
                    </div>
                </div>
            </div>
        </div>
    </nav>
    <script>
        (function() {
            const langToggle = document.getElementById('navLanguageToggle');
            const langMenu = document.getElementById('navLanguageMenu');
            const langOptions = langMenu ? langMenu.querySelectorAll('.lang-option') : [];
            
            function closeMenu(e) {
                if (!langMenu || !langToggle) return;
                if (e && (langMenu.contains(e.target) || langToggle.contains(e.target))) return;
                langMenu.classList.remove('open');
                langToggle.setAttribute('aria-expanded', 'false');
                window.jwebircResetNavDropdown(langMenu);
            }
            
            if (langToggle && langMenu) {
                langToggle.addEventListener('click', (e) => {
                    e.stopPropagation();
                    const willOpen = !langMenu.classList.contains('open');
                    langMenu.classList.toggle('open', willOpen);
                    langToggle.setAttribute('aria-expanded', willOpen ? 'true' : 'false');
                    if (willOpen) {
                        window.jwebircPositionNavDropdown(langToggle, langMenu);
                    } else {
                        window.jwebircResetNavDropdown(langMenu);
                    }
                });
                document.addEventListener('click', closeMenu);
            }
            
            if (langOptions && langOptions.length && window.jwebircSetLanguage) {
                langOptions.forEach((btn) => {
                    btn.addEventListener('click', (e) => {
                        e.preventDefault();
                        window.jwebircSetLanguage(btn.dataset.lang || 'en');
                    });
                });
            }
        })();
    </script>
    
    <!-- Topic Bar -->
    <aside class="topic_frame" id="topic_window" aria-label="Channel Topic">
        <i class="fas fa-info-circle topic-icon"></i>
        <span class="topic-text"></span>
    </aside>
    
    <!-- Chat Window -->
    <main class="chat_frame" id="chat_window" aria-label="Chat Messages" aria-live="polite">
    </main>
    
    <!-- Typing Indicator Bar -->
    <output class="typing-bar" id="typingBar" aria-live="polite">
        <div class="typing-content">
            <span class="typing-text" id="typingText"></span>
            <div class="typing-dots">
                <span class="typing-dot"></span>
                <span class="typing-dot"></span>
                <span class="typing-dot"></span>
            </div>
        </div>
    </output>
    
    <!-- User List -->
    <aside class="right_frame" id="right" aria-label="User List">
        <div class="user-list-header">
            <i class="fas fa-users"></i> <span class="user-count" data-i18n="nav.users">Users</span>
        </div>
    </aside>
    
    <!-- Message Input -->
    <form class="post_frame" aria-label="Message Input" onsubmit="return false;">
        <div class="input-group">
            <button class="btn btn-outline-secondary" type="button" id="emojiBtn" title="Emojis">
                <i class="far fa-smile"></i>
            </button>
            <button class="btn btn-outline-secondary" type="button" id="formatHelpBtn" title="IRC Formatting (Ctrl+B, Ctrl+I, Ctrl+U, ...)">
                <i class="fas fa-question-circle"></i>
            </button>
                 <div class="post-input-wrapper">
                  <div class="post-preview" id="messagePreview" aria-hidden="true"></div>
                  <input type="text" 
                      class="form-control post_field" 
                      autocomplete="off" 
                      id="message" 
                      maxlength="400" 
                      value="" 
                      placeholder="Type a message..."
                      data-i18n-placeholder="chat.placeholder"
                      aria-label="Message input"
                      onkeydown="return submitChatInput(event);">
                 </div>
            <button class="btn btn-primary" 
                    type="button" 
                    onclick="sendText();"
                    aria-label="Send message">
                <i class="fas fa-paper-plane"></i> <span data-i18n="chat.send">Send</span>
            </button>
        </div>
        <!-- Format Help Tooltip -->
        <div id="formatHelp" class="format-help" style="display: none;">
            <div class="format-help-header">
                <span><i class="fas fa-keyboard"></i> <span data-i18n="chat.formatHelp.title">IRC Formatting Shortcuts</span></span>
                <button class="format-help-close" onclick="document.getElementById('formatHelp').style.display='none'">×</button>
            </div>
            <div class="format-help-content">
                    <div class="format-help-item"><kbd>Ctrl+B</kbd> <span style="color: white;"><strong data-i18n="chat.formatHelp.bold">Bold</strong></span></div>
                    <div class="format-help-item"><kbd>Ctrl+I</kbd> <span style="color: white;"><em data-i18n="chat.formatHelp.italic">Italic</em></span></div>
                    <div class="format-help-item"><kbd>Ctrl+U</kbd> <span style="color: white;"><u data-i18n="chat.formatHelp.underline">Underline</u></span></div>
                    <div class="format-help-item"><kbd>Ctrl+L</kbd> <span style="color: white;"><s data-i18n="chat.formatHelp.strike">Strikethrough</s></span></div>
                    <div class="format-help-item"><kbd>Ctrl+M</kbd> <span style="color: white;"><code data-i18n="chat.formatHelp.mono">Monospace</code></span></div>
                    <div class="format-help-item"><kbd>Ctrl+R</kbd> <span style="color: white; filter: invert(1);" data-i18n="chat.formatHelp.reverse">Reverse</span></div>
                    <div class="format-help-item"><kbd>Ctrl+K</kbd> <span style="color: #00aaff;" data-i18n="chat.formatHelp.color">Color (then type numbers)</span></div>
                    <div class="format-help-item"><kbd>Ctrl+O</kbd> <span style="color: white;" data-i18n="chat.formatHelp.reset">Reset all formatting</span></div>
            </div>
        </div>

        <!-- Color Picker (Ctrl+K) -->
        <div id="colorPicker" class="color-picker" style="display: none;" aria-label="IRC color picker">
            <div class="color-picker-header">
                <span><i class="fas fa-palette"></i> <span data-i18n="chat.colorPicker.title">Colors (Ctrl+K)</span></span>
                <button id="colorPickerClose" class="color-picker-close" type="button" aria-label="Close color picker">×</button>
            </div>
            <div class="color-picker-body">
                <div class="color-picker-section" data-color-role="fg">
                    <div class="color-picker-label" data-i18n="chat.colorPicker.foreground">Foreground</div>
                    <div class="color-grid">
                        <button type="button" data-color-code="00" style="background:#ffffff;"></button>
                        <button type="button" data-color-code="01" style="background:#000000;"></button>
                        <button type="button" data-color-code="02" style="background:#00007f;"></button>
                        <button type="button" data-color-code="03" style="background:#009300;"></button>
                        <button type="button" data-color-code="04" style="background:#ff0000;"></button>
                        <button type="button" data-color-code="05" style="background:#7f0000;"></button>
                        <button type="button" data-color-code="06" style="background:#9c009c;"></button>
                        <button type="button" data-color-code="07" style="background:#fc7f00;"></button>
                        <button type="button" data-color-code="08" style="background:#ffff00;"></button>
                        <button type="button" data-color-code="09" style="background:#00fc00;"></button>
                        <button type="button" data-color-code="10" style="background:#009393;"></button>
                        <button type="button" data-color-code="11" style="background:#00ffff;"></button>
                        <button type="button" data-color-code="12" style="background:#0000ff;"></button>
                        <button type="button" data-color-code="13" style="background:#ff00ff;"></button>
                        <button type="button" data-color-code="14" style="background:#7f7f7f;"></button>
                        <button type="button" data-color-code="15" style="background:#d2d2d2;"></button>
                    </div>
                </div>
                <div class="color-picker-section" data-color-role="bg">
                    <div class="color-picker-label" data-i18n="chat.colorPicker.background">Background</div>
                    <div class="color-grid">
                        <button type="button" data-color-code="00" style="background:#ffffff;"></button>
                        <button type="button" data-color-code="01" style="background:#000000;"></button>
                        <button type="button" data-color-code="02" style="background:#00007f;"></button>
                        <button type="button" data-color-code="03" style="background:#009300;"></button>
                        <button type="button" data-color-code="04" style="background:#ff0000;"></button>
                        <button type="button" data-color-code="05" style="background:#7f0000;"></button>
                        <button type="button" data-color-code="06" style="background:#9c009c;"></button>
                        <button type="button" data-color-code="07" style="background:#fc7f00;"></button>
                        <button type="button" data-color-code="08" style="background:#ffff00;"></button>
                        <button type="button" data-color-code="09" style="background:#00fc00;"></button>
                        <button type="button" data-color-code="10" style="background:#009393;"></button>
                        <button type="button" data-color-code="11" style="background:#00ffff;"></button>
                        <button type="button" data-color-code="12" style="background:#0000ff;"></button>
                        <button type="button" data-color-code="13" style="background:#ff00ff;"></button>
                        <button type="button" data-color-code="14" style="background:#7f7f7f;"></button>
                        <button type="button" data-color-code="15" style="background:#d2d2d2;"></button>
                    </div>
                        <button type="button" id="colorPickerClearBg" class="color-picker-clear" data-i18n="chat.colorPicker.clearBg">No background</button>
                </div>
            </div>
            <div class="color-picker-actions">
                    <button type="button" id="colorPickerApply" class="btn btn-primary btn-sm" data-i18n="chat.colorPicker.insert">Insert</button>
            </div>
        </div>
    </form>
</div>

<script>
    window.jwebircLang = "<%= uiLang %>";
    window.user = "<% out.print(paramNick); %>";
    window.chan = "<% out.print(paramChannel); %>";
    window.jwebircConnectionId = <%= multiConnection ? "\"" + connectionId + "\"" : "null" %>;
    window.jwebircChannelStorageKey = <%= multiConnection
            ? ("true".equals(session.getAttribute(connectionScope + "custom_irc_server"))
                ? "\"jwebirc_channels:custom:" + session.getAttribute(connectionScope + "custom_irc_host") + ":"
                    + session.getAttribute(connectionScope + "custom_irc_port") + ":" + session.getAttribute(connectionScope + "custom_irc_tls") + "\""
                : "\"jwebirc_channels:profile:" + session.getAttribute(connectionScope + "server_profile") + "\"")
            : ("true".equals(session.getAttribute("custom_irc_server"))
                ? "\"jwebirc_channels:custom:" + session.getAttribute("custom_irc_host") + ":"
                    + session.getAttribute("custom_irc_port") + ":" + session.getAttribute("custom_irc_tls") + "\""
                : "\"jwebirc_channels\"") %>;
    window.nickMaxLength = parseInt("<%= nickMaxLength %>", 10) || 15;
    // Robust parsing to avoid JS errors if values are not literal booleans/numbers
    window.historyCommandEnabled = "<%= historyCommandEnabled %>" === "true";
    window.historyCommand = "<%= historyCommand %>";
    window.historyCommandDelay = parseInt("<%= historyCommandDelay %>", 10) || 2000;
    window.commandDelayOnJoin = parseInt("<%= commandDelayOnJoin %>", 10) || 300;
    window.listCommandEnabled = "<%= listCommandEnabled %>" === "true";
    
    // Loading screen will be hidden by IRC connection logic
    window.addEventListener('load', function() {
        // Setup format help button
        const formatHelpBtn = document.getElementById('formatHelpBtn');
        const formatHelp = document.getElementById('formatHelp');
        
        if (formatHelpBtn && formatHelp) {
            function positionFormatHelp() {
                const input = document.getElementById('message');
                if (!input) return;
                const rect = input.getBoundingClientRect();
                const vw = window.innerWidth;
                const vh = window.innerHeight;
                const margin = 8;
                const fw = formatHelp.offsetWidth;
                const fh = formatHelp.offsetHeight;

                let top = rect.top - margin - fh;
                if (top < margin) top = rect.bottom + margin;
                top = Math.max(margin, Math.min(top, vh - margin - fh));

                let left = rect.left;
                if (left + fw > vw - margin) left = Math.max(margin, vw - fw - margin);
                left = Math.max(margin, left);

                formatHelp.style.top = top + 'px';
                formatHelp.style.left = left + 'px';
            }

            formatHelpBtn.addEventListener('click', function(e) {
                e.preventDefault();
                e.stopPropagation();
                const isVisible = formatHelp.style.display !== 'none';
                if (isVisible) {
                    formatHelp.style.display = 'none';
                } else {
                    if (formatHelp.parentElement !== document.body) {
                        document.body.appendChild(formatHelp);
                    }
                    formatHelp.style.display = 'block';
                    positionFormatHelp();
                }
            });

            window.addEventListener('resize', function() {
                if (formatHelp.style.display !== 'none') positionFormatHelp();
            });
            
            // Close format help when clicking outside
            document.addEventListener('click', function(e) {
                if (formatHelp.style.display !== 'none' && 
                    !formatHelp.contains(e.target) && 
                    !formatHelpBtn.contains(e.target)) {
                    formatHelp.style.display = 'none';
                }
            });
        }
    });
</script>
<% boolean debugAssetsEnabled = "true".equalsIgnoreCase(application.getInitParameter("jwebirc.debugAssets")); %>
<script>
    window.jwebircPersistentConnection = <%= persistentConnectionEnabled %>;
    window.jwebircPersistentResuming = <%= resumePersistent %>;
</script>
<%
String bundleVersion = (String) application.getAttribute("jwebirc.bundleVersion");
if (bundleVersion == null) {
    bundleVersion = "";
    try (java.io.InputStream stream = application.getResourceAsStream("/file/bundles/asset-bundles.properties")) {
        if (stream != null) {
            java.util.Properties props = new java.util.Properties();
            props.load(stream);
            bundleVersion = props.getProperty("build.id", "").trim();
        }
    } catch (Exception ignored) {
        bundleVersion = "";
    }
    application.setAttribute("jwebirc.bundleVersion", bundleVersion);
}
String bundleQuery = bundleVersion.isEmpty() ? "" : "?v=" + bundleVersion;
%>
<% if (!debugAssetsEnabled) { %>
<script src="file/bundles/chat-app.bundle.min.js<%= bundleQuery %>"></script>
<% } else { %>
<script src="file/cookie-utils.js"></script>
<script src="file/notifications.js"></script>
<script src="file/chat.js"></script>
<script src="file/irc.js"></script> 
<script src="file/post.js"></script> 
<% } %>
<jsp:include page="footer-webchat.jsp"/> 
<%
} else {
%>
<jsp:include page="header.jsp"/>

<script>
    window.jwebircLang = "<%= uiLang %>";
</script>

    <!-- Cookie Warning Banner (login only) -->
    <section id="cookieWarning" class="cookie-warning" aria-label="Cookie Notice" style="display: none;">
        <div class="cookie-warning-content">
            <div class="cookie-warning-icon">
                <i class="fas fa-cookie"></i>
            </div>
            <div class="cookie-warning-text">
                <p class="cookie-warning-title" data-i18n="cookie.title">We Use Cookies</p>
                <p class="cookie-warning-message" data-i18n="cookie.message">
                    This website uses cookies to store your preferences (such as font size and color tone) 
                    and to improve your browsing experience. Cookies are stored only locally in your browser.
                </p>
            </div>
            <div class="cookie-warning-actions">
                <button id="cookieAccept" class="cookie-btn cookie-btn-accept" aria-label="Accept cookie notice" data-i18n="cookie.accept" data-i18n-aria-label="cookie.accept">
                    <i class="fas fa-check"></i> Accept
                </button>
            </div>
        </div>
    </section>

    <script>
        // Cookie Warning Management (login page only)
        function initCookieWarning() {
            const warningElement = document.getElementById('cookieWarning');
            const acceptButton = document.getElementById('cookieAccept');
            
            if (!warningElement || !acceptButton) return;
            
            // Check if user has already acknowledged cookies
            const cookieAcknowledged = localStorage.getItem('cookie_warning_acknowledged');
            
            // Show only when login UI is present
            const isLoginPage = document.querySelector('.login-container') !== null;
            
            if (!cookieAcknowledged && isLoginPage) {
                setTimeout(() => {
                    warningElement.style.display = '';
                }, 400);
            }
            
            acceptButton.addEventListener('click', () => {
                localStorage.setItem('cookie_warning_acknowledged', 'true');
                warningElement.style.display = 'none';
            });
        }
        
        if (document.readyState === 'loading') {
            document.addEventListener('DOMContentLoaded', initCookieWarning);
        } else {
            initCookieWarning();
        }
    </script>

<!-- CAPTCHA Scripts -->
<% 
    String activeCaptchaType = (captchaEnabled != null && captchaEnabled.equalsIgnoreCase("true") && captchaError == null) ? captchaType : "NONE";
    String activeSiteKey = "";

    if (!"NONE".equalsIgnoreCase(activeCaptchaType)) {
        if (activeCaptchaType.equalsIgnoreCase("TURNSTILE")) {
            activeSiteKey = turnstileSiteKey;
%>
<script src="https://challenges.cloudflare.com/turnstile/v0/api.js" async defer></script>
<%
        } else if (activeCaptchaType.equalsIgnoreCase("RECAPTCHA_V2")) {
            activeSiteKey = recaptchaV2SiteKey;
%>
<script src="https://www.google.com/recaptcha/api.js" async defer></script>
<%
        } else if (activeCaptchaType.equalsIgnoreCase("RECAPTCHA_V3")) {
            activeSiteKey = recaptchaV3SiteKey;
%>
<script src="https://www.google.com/recaptcha/api.js?render=<%= activeSiteKey %>"></script>
<%
        } else if (activeCaptchaType.equalsIgnoreCase("RECAPTCHA_ENTERPRISE")) {
            activeSiteKey = recaptchaEnterpriseSiteKey;
%>
<script src="https://www.google.com/recaptcha/enterprise.js?render=<%= activeSiteKey %>"></script>
<%
        }
    }
%>

<script>
    document.body.classList.add('login-page');
    document.body.classList.toggle('default-server-only', <%= !customServerAvailable %>);
</script>
<nav class="login-server-sidebar" data-i18n-aria-label="nav.serverNavigation" aria-label="Server navigation">
    <button class="login-tree-login" type="button" aria-current="page">
        <i class="fas fa-right-to-bracket"></i> <span data-i18n="nav.login">Login</span>
    </button>
    <button class="login-tree-about" type="button" data-login-about>
        <i class="fas fa-circle-info"></i> <span data-i18n="login.about">About</span>
    </button>
    <button class="login-tree-about" type="button" data-return-chat hidden>
        <i class="fas fa-comments"></i> <span data-i18n="nav.returnToChat">Return to chat</span>
    </button>
    <% if (customServerAvailable) { %>
    <button class="server-manage-button" type="button"
            data-login-manage-servers aria-expanded="false" aria-controls="multiServerAddPanel">
        <span data-i18n="nav.manageServers">Manage servers</span>
        <span class="server-manage-count" data-server-selection-count>1/<%= maxConnections %></span>
    </button>
    <% } %>
</nav>

<div class="login-container">
    <section class="login-hero" aria-hidden="true">
        <div class="login-hero-mark"><i class="fas fa-comment-dots"></i></div>
        <h1><span data-i18n="login.hero.title">Talk in real time.</span></h1>
        <p data-i18n="login.hero.text">A fast, modern IRC client in your browser. No install, no account needed.</p>
        <ul class="login-hero-features">
            <li><i class="fas fa-bolt"></i><span data-i18n="login.hero.feature1">Instant WebSocket connection</span></li>
            <li><i class="fas fa-shield-halved"></i><span data-i18n="login.hero.feature2">Encrypted with TLS and SASL support</span></li>
            <li><i class="fas fa-palette"></i><span data-i18n="login.hero.feature3">Dark and light themes, built for mobile too</span></li>
        </ul>
    </section>
    <div class="login-card">
        <div class="login-header">
            <h2><%= session.getAttribute("irc_network_name") != null ? session.getAttribute("irc_network_name") : "IRC" %></h2>
            <p class="text-muted" data-i18n="login.subtitle">Join the conversation</p>
        </div>
        <% if (captchaError != null) { %>
        <div class="captcha-error-card" style="filter: hue-rotate(<%= userHue %>deg); font-size: <%= userFontSize %>px; text-align: center; padding: 1.5rem 1rem;">
            <div style="font-size: 3rem; margin-bottom: 1rem; color: var(--primary-color);">⚠️</div>
            <h3 style="margin-bottom: 0.75rem; color: var(--text-primary); font-weight: 700;" data-i18n="login.captchaFailed">CAPTCHA Verification Failed</h3>
            <p style="color: var(--text-secondary); margin-bottom: 1.25rem; line-height: 1.6;" data-i18n="login.captchaFailedDetail"><%= captchaError %></p>
            <button class="btn btn-primary w-100" onclick="window.history.back();" data-i18n="login.back">Back</button>
        </div>
        <%
            return;
        }
        %>
        
        <script>
            function setCookie(name, value, days = 365) {
                return window.jwebircSetCookie(name, value, days);
            }

            function getCookie(name) {
                return window.jwebircGetCookie(name);
            }

            // Read URL parameters
            function getUrlParameter(name) {
                const urlParams = new URLSearchParams(window.location.search);
                return urlParams.get(name);
            }
            
            // Toggle SASL authentication fields
            function toggleSaslFields() {
                const checkbox = document.getElementById('useSaslAuth');
                const saslFields = document.getElementById('saslFields');
                if (checkbox && saslFields) {
                    saslFields.style.display = checkbox.checked ? 'block' : 'none';
                    // Persist cookie
                    setCookie('jwebirc_useSasl', checkbox.checked ? 'true' : 'false');
                }
            }

            function togglePersistentFields() {
                const enabled = document.getElementById('persistentConnection').checked;
                document.getElementById('persistentFields').style.display = enabled ? 'block' : 'none';
                document.getElementById('persistentUsername').required = enabled;
                document.getElementById('persistentPassword').required = enabled;
            }

            let channelRestoredFromCookie = false;
            function clearRestoredChannelForCustomServer() {
                if (channelRestoredFromCookie) {
                    document.getElementById('channelInput').value = '';
                    channelRestoredFromCookie = false;
                }
            }
            function toggleCustomServerFields() {
                const enabled = document.getElementById('customServer').checked;
                document.getElementById('customServerFields').style.display = enabled ? 'block' : 'none';
                document.getElementById('customServerHost').required = false;
                document.getElementById('customServerPort').required = false;
                const saslMechanismGroup = document.getElementById('saslMechanismGroup');
                if (saslMechanismGroup) {
                    saslMechanismGroup.style.display = enabled ? 'block' : 'none';
                }
                if (enabled) {
                    clearRestoredChannelForCustomServer();
                }
            }
            
            // Restore form values on load
            window.addEventListener('DOMContentLoaded', function() {
                const nickInput = document.getElementById('nickInput');
                const channelInput = document.getElementById('channelInput');
                const useSaslCheckbox = document.getElementById('useSaslAuth');
                const customServer = document.getElementById('customServer');
                const customHost = document.getElementById('customServerHost');
                const customPort = document.getElementById('customServerPort');
                const customTls = document.getElementById('customServerTls');
                if (customServer) {
                    try {
                        const saved = JSON.parse(localStorage.getItem('jwebirc_custom_server') || 'null');
                        if (saved && typeof saved.host === 'string' && typeof saved.port === 'string') {
                            customHost.value = saved.host;
                            customPort.value = saved.port;
                            customTls.checked = saved.tls === true;
                            const savedMechanism = document.getElementById('saslMechanism');
                            if (savedMechanism && typeof saved.saslMechanism === 'string') {
                                savedMechanism.value = saved.saslMechanism;
                            }
                        }
                    } catch (error) {
                        console.warn('Could not restore custom IRC server:', error);
                    }
                }
                
                // URL parameters take priority
                const urlChannels = getUrlParameter('channels') || getUrlParameter('channel');
                const urlName = getUrlParameter('name');
                
                // If no URL parameters exist, fall back to cookie values
                if (nickInput && !urlName && !nickInput.value) {
                    const savedNick = getCookie('jwebirc_nick');
                    if (savedNick) {
                        nickInput.value = savedNick;
                    }
                }
                
                if (channelInput && !urlChannels && !channelInput.value) {
                    const savedChannel = getCookie('jwebirc_channel');
                    if (savedChannel) {
                        channelInput.value = savedChannel;
                        channelRestoredFromCookie = true;
                    }
                }
                if (channelInput) {
                    channelInput.addEventListener('input', function() { channelRestoredFromCookie = false; });
                }
                if (customServer && customServer.checked) {
                    toggleCustomServerFields();
                }
                
                // Load SASL checkbox state from cookie
                if (useSaslCheckbox) {
                    const savedUseSasl = getCookie('jwebirc_useSasl');
                    if (savedUseSasl === 'true') {
                        useSaslCheckbox.checked = true;
                        toggleSaslFields();
                    }
                }
                
                // Save form values to cookies on submit
                const loginForm = document.forms['login'];
                if (loginForm) {
                    loginForm.addEventListener('submit', function() {
                        if (customServer && customServer.checked) {
                            try {
                                const mechanismSelect = document.getElementById('saslMechanism');
                                localStorage.setItem('jwebirc_custom_server', JSON.stringify({
                                    host: customHost.value, port: customPort.value, tls: customTls.checked,
                                    saslMechanism: mechanismSelect ? mechanismSelect.value : 'PLAIN'
                                }));
                            } catch (error) {
                                console.warn('Could not save custom IRC server:', error);
                            }
                        }
                        if (nickInput && nickInput.value) {
                            setCookie('jwebirc_nick', nickInput.value);
                        }
                        if (channelInput && channelInput.value && !(customServer && customServer.checked)) {
                            setCookie('jwebirc_channel', channelInput.value);
                        }
                    });
                }
            });
        </script>
        
        <form method="POST" name="login" action="" target="_top" accept-charset="utf-8" class="login-form" id="loginForm">
            <input name="connect" value="true" type="hidden">
            <input type="hidden" id="captchaToken" name="captchaToken" value="">
            <input type="hidden" id="uiLang" name="lang" value="<%= uiLang %>">
            <% if (persistentError != null) { %>
            <div class="alert alert-danger" role="alert"><%= persistentError %></div>
            <% } %>
            <% if (serverError != null) { %>
            <div class="alert alert-danger" role="alert"><%= serverError %></div>
            <% } %>
            <% if (customServerAvailable) { %>
            <div class="login-selected-servers">
                <strong data-i18n="login.selectedServers">Selected servers</strong>
                <div aria-live="polite">
                    <span data-selected-server-names></span>
                    <span data-no-selected-servers data-i18n="login.noSelectedServers" hidden>No server selected</span>
                </div>
            </div>
            <% } %>
            
            <!-- Basic Information -->
            <div class="form-section">
                <div class="form-floating mb-3">
                    <input class="form-control" 
                           id="nickInput"
                           maxlength="<%= nickMaxLength %>" 
                           name="nick" 
                           value="<% out.print(paramN); %>" 
                           required
                           autocomplete="username"
                           pattern="[a-zA-Z0-9_\-\[\]\{\}\\\|]+"
                           placeholder=" ">
                    <label for="nickInput">
                        <i class="fas fa-user"></i> <span data-i18n="login.nickname">Nickname</span>
                    </label>
                </div>
                
                <div class="form-floating mb-3">
                    <input class="form-control" 
                           id="channelInput"
                           maxlength="200" 
                           name="channel" 
                           value="<% out.print(paramC); %>" 
                           autocomplete="off"
                           placeholder=" ">
                    <label for="channelInput">
                        <i class="fas fa-hashtag"></i> <span data-i18n="login.channel">Channel</span>
                    </label>
                </div>
                <div class="form-text" style="margin-top: -0.75rem; margin-bottom: 1rem; font-size: 0.75rem; color: #999;">
                    <i class="fas fa-info-circle"></i> <span data-i18n="login.channelHint">Optional - leave empty to join no channel</span>
                </div>
            </div>

            <fieldset class="multi-server-selector" data-max-connections="<%= maxConnections %>"
                      data-max-saved-servers="<%= maxSavedServers %>" hidden>
                <legend><span data-i18n="login.selectServers">Select servers</span>
                    <span id="serverSelectionCount">1/<%= maxConnections %></span>
                </legend>
                <label class="multi-server-choice">
                    <input type="checkbox" name="serverChoice" value="default" data-server-choice="default" checked>
                    <span><%= ircNetworkName %></span>
                </label>
                <% for (String[] profile : serverProfiles) { %>
                <label class="multi-server-choice">
                    <input type="checkbox" name="serverChoice" value="<%= profile[0] %>" data-server-choice="<%= profile[0] %>">
                    <span><%= profile[1] %></span>
                    <small><%= profile[2] %>:<%= profile[3] %></small>
                </label>
                <% } %>
            </fieldset>
            
            <% if (customServerAvailable) { %>
            <div class="form-section" id="customServerSettings" hidden style="margin-top: 1.5rem;">
                <div class="form-check mb-3">
                    <input class="form-check-input" type="checkbox" id="customServer" name="customServer"
                           value="true" data-server-choice="custom" onchange="toggleCustomServerFields()" <%= connectSubmitted && customServerRequested ? "checked" : "" %>>
                    <label class="form-check-label" for="customServer" data-i18n="login.server.customDetails">Custom server details</label>
                </div>
                <div id="customServerFields" style="display: none;">
                    <div class="form-floating mb-3">
                        <input class="form-control" id="customServerHost" name="customServerHost"
                               maxlength="253" autocomplete="off" placeholder=" ">
                        <label for="customServerHost" data-i18n="login.server.host">Server hostname or IP</label>
                    </div>
                    <div class="form-floating mb-3">
                        <input class="form-control" type="number" id="customServerPort" name="customServerPort"
                               min="1" max="65535" value="6697" placeholder=" ">
                        <label for="customServerPort" data-i18n="login.server.port">Port</label>
                    </div>
                    <div class="form-check mb-3">
                        <input class="form-check-input" type="checkbox" id="customServerTls" name="customServerTls" value="true" checked>
                        <label class="form-check-label" for="customServerTls" data-i18n="login.server.tls">Use TLS</label>
                    </div>
                    <div class="form-text" style="color: var(--text-secondary); font-size: 0.875rem;" data-i18n="login.server.info">Only public addresses are allowed. TLS is recommended, especially when using passwords.</div>
                </div>
            </div>
            <% } %>

            <% if (accountLoginAvailable) { %>
            <div class="form-section" style="margin-top: 1.5rem; padding-top: 1.5rem; border-top: 1px solid var(--surface-border);">
                <div class="mb-3" style="background-color: var(--surface-tint); border: 1px solid var(--surface-border-strong); border-radius: 8px; padding: 1rem;">
                    <div style="display: flex; align-items: center; gap: 12px;">
                        <input class="form-check-input" 
                               type="checkbox" 
                               id="useSaslAuth" 
                               name="useSasl" 
                               value="true" 
                               onchange="toggleSaslFields()" 
                               style="width: 20px; height: 20px; margin: 0; cursor: pointer; flex-shrink: 0; border: 2px solid #5865f2; background-color: transparent; border-radius: 4px;">
                        <label class="form-check-label" for="useSaslAuth" style="cursor: pointer; margin: 0; flex: 1; display: flex; align-items: center; gap: 8px;">
                            <i class="fas fa-key" style="color: var(--primary-color); font-size: 1.1rem;"></i>
                            <div style="flex: 1;">
                                <span style="font-size: 0.95rem; font-weight: 500; color: var(--text-primary);" data-i18n="login.sasl.title">I have an account</span>
                                <% if (serviceLoginActive) { %>
                                <span style="margin-left: 8px; font-size: 0.8rem; color: var(--text-muted);" data-i18n="login.service.subtitle">(Log in via network services)</span>
                                <% } else { %>
                                <span style="margin-left: 8px; font-size: 0.8rem; color: var(--text-muted);" data-i18n="login.sasl.subtitle">(Use SASL authentication)</span>
                                <% } %>
                            </div>
                        </label>
                    </div>
                </div>
                
                <div id="saslFields" style="display: none; margin-top: 0.5rem;">
                    <div class="form-floating mb-3">
                        <input class="form-control" 
                               id="saslUsername"
                               maxlength="50" 
                               name="saslUsername" 
                               autocomplete="username"
                               placeholder=" ">
                        <label for="saslUsername">
                            <i class="fas fa-user-shield"></i> <span data-i18n="login.sasl.username">Account name</span>
                        </label>
                    </div>
                    
                    <div class="form-floating mb-3">
                        <input class="form-control" 
                               type="password"
                               id="saslPassword"
                               maxlength="200" 
                               name="saslPassword" 
                               autocomplete="current-password"
                               placeholder=" ">
                        <label for="saslPassword">
                            <i class="fas fa-lock"></i> <span data-i18n="login.sasl.password">Password</span>
                        </label>
                    </div>

                    <% if (customServerAvailable && !serviceLoginActive) { %>
                    <div class="form-floating mb-3" id="saslMechanismGroup" style="display: none;">
                        <select class="form-select" id="saslMechanism" name="saslMechanism">
                            <option value="PLAIN">PLAIN</option>
                            <option value="SCRAM-SHA-256">SCRAM-SHA-256</option>
                            <option value="SCRAM-SHA-512">SCRAM-SHA-512</option>
                        </select>
                        <label for="saslMechanism">
                            <i class="fas fa-shield-alt"></i> <span data-i18n="login.sasl.mechanism">Authentication mechanism</span>
                        </label>
                    </div>
                    <% } %>

                </div>
            </div>
            <% } %>
            <% if (persistentConnectionAvailable) { %>
            <div class="form-section" style="margin-top: 1.5rem;">
                    <div class="form-check mb-3">
                        <input class="form-check-input"
                               type="checkbox"
                               id="persistentConnection"
                               name="persistentConnection"
                               onchange="togglePersistentFields()"
                               value="true">
                        <label class="form-check-label" for="persistentConnection">
                            <i class="fas fa-plug"></i>
                            <span data-i18n="login.persistent.option">Keep me online after closing this page</span>
                        </label>
                        <div class="form-text" style="font-size: 0.8rem; color: #999;">
                            <span data-i18n="login.persistent.info">Requires a privileged jWebIRC account, separate from SASL. Use /quit to disconnect; only enable on a trusted device.</span>
                        </div>
                    </div>
                    <div id="persistentFields" style="display: none;">
                        <div class="form-floating mb-3">
                            <input class="form-control" id="persistentUsername" name="persistentUsername"
                                   maxlength="64" autocomplete="username" placeholder=" ">
                            <label for="persistentUsername" data-i18n="login.persistent.username">Privileged account name</label>
                        </div>
                        <div class="form-floating mb-3">
                            <input class="form-control" type="password" id="persistentPassword" name="persistentPassword"
                                   maxlength="200" autocomplete="current-password" placeholder=" ">
                            <label for="persistentPassword" data-i18n="login.persistent.password">Privileged account password</label>
                        </div>
                    </div>
                </div>
            <% } %>
            
            <!-- CAPTCHA Widget -->
            <% if (captchaEnabled != null && captchaEnabled.equalsIgnoreCase("true") && captchaError == null) { %>
            <div class="form-section" style="margin-top: 1.5rem; padding-top: 1.5rem; border-top: 1px solid rgba(255, 255, 255, 0.1);">
                <div class="mb-3" style="text-align: center;">
                    <% if (captchaType.equalsIgnoreCase("TURNSTILE")) { %>
                        <!-- Cloudflare Turnstile -->
                        <div class="cf-turnstile" data-sitekey="<%= turnstileSiteKey %>" data-callback="onCaptchaSuccess" style="display: inline-block;"></div>
                    <% } else if (captchaType.equalsIgnoreCase("RECAPTCHA_V2")) { %>
                        <!-- Google reCAPTCHA v2 -->
                        <div class="g-recaptcha" data-sitekey="<%= recaptchaV2SiteKey %>" data-callback="onCaptchaSuccess" style="display: inline-block;"></div>
                    <% } else if (captchaType.equalsIgnoreCase("RECAPTCHA_V3")) { %>
                        <!-- Google reCAPTCHA v3 (invisible) -->
                        <input type="hidden" id="recaptchaV3Token" name="recaptchaV3Token">
                        <small class="text-muted" style="display: block; margin-top: -0.5rem;">
                            <i class="fas fa-shield-alt"></i> <span data-i18n="login.protectedV3">Protected by reCAPTCHA v3</span>
                        </small>
                    <% } else if (captchaType.equalsIgnoreCase("RECAPTCHA_ENTERPRISE")) { %>
                        <!-- Google reCAPTCHA Enterprise (invisible) -->
                        <input type="hidden" id="recaptchaEnterpriseToken" name="recaptchaEnterpriseToken">
                        <small class="text-muted" style="display: block; margin-top: -0.5rem;">
                            <i class="fas fa-shield-alt"></i> <span data-i18n="login.protectedEnterprise">Protected by reCAPTCHA Enterprise</span>
                        </small>
                    <% } %>
                </div>
            </div>
            <% } %>
            
            <div style="margin-top: 2rem;">
                <button class="btn btn-primary btn-lg w-100" type="submit" id="submitBtn">
                    <i class="fas fa-sign-in-alt"></i> <span data-i18n="login.join">Join Chat</span>
                </button>
                
                <% if (chatnappingEnabled != null && chatnappingEnabled.equalsIgnoreCase("true")) { %>
                <!-- Chatnapping Link Button -->
                <button type="button" class="btn btn-outline-secondary btn-sm w-100 mt-2" onclick="generateChatnappingLink()" style="font-size: 0.85rem;">
                    <i class="fas fa-link"></i> <span data-i18n="login.embed">Generate Embed Link</span>
                </button>
                <% } %>
            </div>
        </form>
        
        <div class="login-footer">
            <small class="text-muted">
                    <i class="fas fa-shield-alt"></i> <span data-i18n="login.secure">Secure connection</span> &bull; 
                    <i class="fas fa-globe"></i> <span data-i18n="login.websocket">WebSocket supported</span> &bull;
                    <a href="about.jsp" style="color: var(--primary-color); text-decoration: none;"><i class="fas fa-info-circle"></i> <span data-i18n="login.about">About</span></a>
            </small>
        </div>
    </div>
</div>

<!-- CAPTCHA JavaScript -->
<script>
    window.jwebircServerProfiles = <%= serverProfilesJson.replace("<", "\\u003c").replace(">", "\\u003e").replace("&", "\\u0026") %>;
    const captchaEnabled = <%= (captchaEnabled != null && captchaEnabled.equalsIgnoreCase("true")) ? "true" : "false" %>;
    const captchaType = "<%= activeCaptchaType %>";
    const captchaSiteKey = "<%= activeSiteKey %>";
    window.captchaEnabled = captchaEnabled;
    window.captchaType = captchaType;
    window.captchaSiteKey = captchaSiteKey;

    function getCaptchaTokenValue() {
        const tokenField = document.getElementById('captchaToken');
        if (!tokenField) return '';
        if (tokenField.value) return tokenField.value;

        // Fallback to provider default fields in case callbacks were skipped
        const recaptchaField = document.querySelector('textarea[name="g-recaptcha-response"]');
        if (recaptchaField && recaptchaField.value) {
            tokenField.value = recaptchaField.value;
            return recaptchaField.value;
        }

        const turnstileField = document.querySelector('input[name="cf-turnstile-response"]');
        if (turnstileField && turnstileField.value) {
            tokenField.value = turnstileField.value;
            return turnstileField.value;
        }

        return '';
    }
    
    // CAPTCHA success callback
    function onCaptchaSuccess(token) {
        document.getElementById('captchaToken').value = token;
    }
    
    // Form submission handler
    document.getElementById('loginForm').addEventListener('submit', function(e) {
        if (window.jwebircMultiSubmitting) {
            return false;
        }
        if (!captchaEnabled) {
            return true;
        }
        
        if (captchaType === 'RECAPTCHA_V3') {
            e.preventDefault();
            grecaptcha.ready(function() {
                grecaptcha.execute(captchaSiteKey, {action: 'login'}).then(function(token) {
                    document.getElementById('captchaToken').value = token;
                    document.getElementById('loginForm').submit();
                });
            });
            return false;
        } else if (captchaType === 'RECAPTCHA_ENTERPRISE') {
            e.preventDefault();
            grecaptcha.enterprise.ready(function() {
                grecaptcha.enterprise.execute(captchaSiteKey, {action: 'login'}).then(function(token) {
                    document.getElementById('captchaToken').value = token;
                    document.getElementById('loginForm').submit();
                });
            });
            return false;
        } else {
            // For TURNSTILE and RECAPTCHA_V2, check if token is set
            const token = getCaptchaTokenValue();
            if (!token) {
                    const translate = window.jwebircTranslate || function() { return 'Please complete the CAPTCHA verification.'; };
                    alert(translate('login.captchaComplete'));
                e.preventDefault();
                return false;
            }
        }
        
        return true;
    });
    
    // =============== CHATNAPPING FEATURE ===============
    function tEmbed(key, fallback, replacements) {
        const translate = window.jwebircTranslate;
        if (typeof translate === 'function') {
            const res = translate(key, replacements);
            if (res && res !== key) return res;
        }
        let text = fallback || key;
        if (replacements) {
            Object.keys(replacements).forEach((rk) => {
                text = text.replace('{' + rk + '}', replacements[rk]);
            });
        }
        return text;
    }

    // =============== CHATNAPPING FEATURE ===============
    function generateChatnappingLink() {
        // Get current or default values
        const nickInput = document.getElementById('nickInput');
        const channelInput = document.getElementById('channelInput');
        
        const defaultNick = '<%= session.getAttribute("chatnapping_default_nick") != null ? session.getAttribute("chatnapping_default_nick") : "" %>';
        const defaultChannel = '<%= session.getAttribute("chatnapping_default_channel") != null ? session.getAttribute("chatnapping_default_channel") : "" %>';
        
        const currentNick = nickInput && nickInput.value ? nickInput.value : defaultNick;
        const currentChannel = channelInput && channelInput.value ? channelInput.value : defaultChannel;
        
        // Get UI preferences from localStorage (login options)
        let defaultFontSize = 14;
        let defaultHue = 0;
        let defaultHideTopic = false;
        let defaultHideNicklist = false;
        let defaultEnableSidebar = false;
        let defaultNotifications = true;
        let defaultNotificationSound = true;
        try {
            const stored = getCookie('jwebirc_ui') || localStorage.getItem('jwebirc_ui');
            if (stored) {
                const parsed = JSON.parse(stored);
                defaultFontSize = parsed.fontSize || 14;
                defaultHue = parsed.hue || 0;
                defaultHideTopic = parsed.hideTopic || false;
                defaultHideNicklist = parsed.hideNicklist || false;
                defaultEnableSidebar = parsed.enableSidebar || false;
                defaultNotifications = parsed.notificationsEnabled !== false;
                defaultNotificationSound = parsed.notificationSound !== false;
            }
        } catch (e) {
            // Use defaults if localStorage is unavailable
        }
        
        // Get current primary color from CSS variables
        const primaryColor = getComputedStyle(document.documentElement).getPropertyValue('--primary-color').trim() || '#5865f2';
        
        // Create configuration modal
        const configModal = document.createElement('div');
        configModal.style.cssText = 'position: fixed; top: 0; left: 0; width: 100%; height: 100%; background: rgba(0,0,0,0.7); z-index: 9999; display: flex; align-items: center; justify-content: center;';
        
        const configContent = document.createElement('div');
        configContent.style.cssText = 'background: #2d2d3d; color: #ffffff; padding: 30px; border-radius: 8px; max-width: 600px; width: 90%; max-height: 90vh; overflow-y: auto; box-shadow: 0 4px 20px rgba(0,0,0,0.5);';
        
        const displayCurrent = tEmbed('embed.displayCurrent', 'Current: {font}px font, {hue}° hue', { font: defaultFontSize, hue: defaultHue });
        const nickLabel = tEmbed('embed.nickname', 'Nickname:');
        const channelLabel = tEmbed('embed.channel', 'Channel:');
        const nicknamePlaceholder = tEmbed('embed.nicknamePlaceholder', 'Enter nickname');
        const channelPlaceholder = tEmbed('embed.channelPlaceholder', 'Enter channel (e.g., #lobby)');
        const nicknameHint = tEmbed('embed.nicknameHint', 'Use * for random digit (e.g., Guest* becomes Guest7)');
        const channelHint = tEmbed('embed.channelHint', 'Leave empty to skip auto-join. Multiple channels: #channel1,#channel2');

        configContent.innerHTML = '' +
            '<h3 style="margin-top: 0; color: ' + primaryColor + ';"><i class="fas fa-cog"></i> ' + tEmbed('embed.title', 'Configure Embed Link') + '</h3>' +
            '<p style="color: #d0d0d0; margin-bottom: 20px;">' + tEmbed('embed.subtitle', 'Customize the nickname and channel for the embed link:') + '</p>' +
            '<div style="margin-bottom: 20px;">' +
                '<label style="display: block; font-weight: bold; margin-bottom: 5px; color: #ffffff;">' +
                    '<i class="fas fa-user"></i> ' + nickLabel +
                '</label>' +
                '<input type="text" id="embedNick" value="" ' +
                       'style="width: 100%; padding: 10px; border: 1px solid #555; background: #404050; color: #ffffff; border-radius: 4px; font-size: 14px;" ' +
                       'placeholder="' + nicknamePlaceholder + '">' +
                '<small style="display: block; margin-top: 5px; color: #a0a0a0;">' +
                    nicknameHint +
                '</small>' +
            '</div>' +
            '<div style="margin-bottom: 20px;">' +
                '<label style="display: block; font-weight: bold; margin-bottom: 5px; color: #ffffff;">' +
                    '<i class="fas fa-hashtag"></i> ' + channelLabel +
                '</label>' +
                '<input type="text" id="embedChannel" value="" ' +
                       'style="width: 100%; padding: 10px; border: 1px solid #555; background: #404050; color: #ffffff; border-radius: 4px; font-size: 14px;" ' +
                       'placeholder="' + channelPlaceholder + '">' +
                '<small style="display: block; margin-top: 5px; color: #a0a0a0;">' +
                    channelHint +
                '</small>' +
            '</div>' +
            '<div style="background: rgba(88, 101, 242, 0.1); border-left: 4px solid ' + primaryColor + '; padding: 12px; border-radius: 4px; margin-top: 20px; margin-bottom: 20px;">' +
                '<small style="color: #d0d0d0;">' +
                    '<i class="fas fa-info-circle" style="color: ' + primaryColor + ';"></i> <strong>' + tEmbed('embed.displaySettings', 'Display Settings:') + '</strong><br>' +
                    tEmbed('embed.displayNote', 'Font size and color theme will be taken from your current login options settings.') + '<br>' +
                    displayCurrent +
                '</small>' +
            '</div>' +
            '<div style="text-align: right;">' +
                '<button id="btnGenerateLink" style="padding: 10px 24px; background: ' + primaryColor + '; color: white; border: none; border-radius: 4px; cursor: pointer; margin-right: 8px; font-size: 14px; transition: background 0.2s;">' +
                    '<i class="fas fa-check"></i> ' + tEmbed('embed.generate', 'Generate Link') +
                '</button>' +
                '<button id="btnCancelConfig" style="padding: 10px 24px; background: #555565; color: white; border: none; border-radius: 4px; cursor: pointer; font-size: 14px; transition: background 0.2s;">' +
                    '<i class="fas fa-times"></i> ' + tEmbed('embed.cancel', 'Cancel') +
                '</button>' +
            '</div>';
        
        configModal.appendChild(configContent);
        document.body.appendChild(configModal);
        
        // Set the current values after the modal is added to DOM
        document.getElementById('embedNick').value = currentNick;
        document.getElementById('embedChannel').value = currentChannel;
        
        // Handle Generate button
        document.getElementById('btnGenerateLink').onclick = function() {
            const nickname = document.getElementById('embedNick').value;
            const channels = document.getElementById('embedChannel').value;
            
            configModal.remove();
            showGeneratedLink(nickname, channels, defaultFontSize, defaultHue, defaultHideTopic, defaultHideNicklist, defaultEnableSidebar, defaultNotifications, defaultNotificationSound);
        };
        
        // Handle Cancel button
        document.getElementById('btnCancelConfig').onclick = function() {
            configModal.remove();
        };
        
        // Handle click outside
        configModal.onclick = function(e) {
            if (e.target === configModal) {
                configModal.remove();
            }
        };
    }
    
    function showGeneratedLink(nickname, channels, overrideFontSize, overrideHue, overrideHideTopic, overrideHideNicklist, overrideEnableSidebar, overrideNotifications, overrideNotificationSound) {
        const baseUrl = new URL(window.location.href);
        baseUrl.search = '';
        baseUrl.hash = '';
        const currentLangInput = document.getElementById('uiLang');
        const currentLang = (currentLangInput && currentLangInput.value) || (typeof window.jwebircLang === 'string' ? window.jwebircLang : 'en');
        
        // Get current template
        let currentTemplate = null;
        try {
            if (window.TemplateSystem && window.TemplateSystem.currentTemplate) {
                currentTemplate = window.TemplateSystem.currentTemplate;
            }
        } catch (e) {
            // Fallback: Try to get from cookie
            const cookies = document.cookie.split(';');
            for (let cookie of cookies) {
                const [name, value] = cookie.trim().split('=');
                if (name === 'jwebirc_template') {
                    currentTemplate = value;
                    break;
                }
            }
        }
        
        // Use provided values or get defaults
        const fontSize = overrideFontSize !== undefined ? overrideFontSize : 14;
        const hue = overrideHue !== undefined ? overrideHue : 0;
        const hideTopic = overrideHideTopic !== undefined ? overrideHideTopic : false;
        const hideNicklist = overrideHideNicklist !== undefined ? overrideHideNicklist : false;
        const enableSidebar = overrideEnableSidebar !== undefined ? overrideEnableSidebar : false;
        const notifications = overrideNotifications !== false;
        const notificationSound = overrideNotificationSound !== false;
        
        let url = baseUrl.toString() + '?';
        let hasParams = false;
        
        if (currentLang) {
            url += 'lang=' + encodeURIComponent(currentLang);
            hasParams = true;
        }
        if (nickname && nickname.trim()) {
            url += (hasParams ? '&' : '') + 'name=' + encodeURIComponent(nickname);
            hasParams = true;
        }
        if (channels && channels.trim()) {
            url += (hasParams ? '&' : '') + 'channels=' + encodeURIComponent(channels);
            hasParams = true;
        }
        // Add template preference
        if (currentTemplate) {
            url += (hasParams ? '&' : '') + 'template=' + encodeURIComponent(currentTemplate);
            hasParams = true;
        }
        // Add UI preferences to URL
        url += (hasParams ? '&' : '') + 'fontSize=' + fontSize;
        hasParams = true;
        url += '&hue=' + hue;
        if (hideTopic) {
            url += '&hideTopic=true';
        }
        if (hideNicklist) {
            url += '&hideNicklist=true';
        }
        // Add sidebar preference
        if (enableSidebar) {
            url += '&enableSidebar=true';
        }
        // Add notification preferences
        if (!notifications) {
            url += '&notificationsEnabled=false';
        }
        if (!notificationSound) {
            url += '&notificationSound=false';
        }

        // Auto-connect the embedded chat (skip if CAPTCHA is required, since
        // an iframe cannot solve one - the user would just see the form).
        if (typeof captchaEnabled !== 'undefined' && !captchaEnabled) {
            url += '&connect=true';
        }

        const embedCode = '<iframe src="' + url.replace(/"/g, '&quot;') + '" width="800" height="600" frameborder="0" style="border: 1px solid #555;"></iframe>';
        
        // Get primary color for theming
        const primaryColor = getComputedStyle(document.documentElement).getPropertyValue('--primary-color').trim() || '#5865f2';
        
        // Show result modal
        const modal = document.createElement('div');
        modal.style.cssText = 'position: fixed; top: 0; left: 0; width: 100%; height: 100%; background: rgba(0,0,0,0.7); z-index: 9999; display: flex; align-items: center; justify-content: center;';
        
        const modalContent = document.createElement('div');
        modalContent.style.cssText = 'background: #2d2d3d; color: #ffffff; padding: 30px; border-radius: 8px; max-width: 700px; width: 90%; max-height: 90vh; overflow-y: auto; box-shadow: 0 4px 20px rgba(0,0,0,0.5);';
        
        const title = document.createElement('h3');
        title.style.cssText = 'margin-top: 0; color: ' + primaryColor + ';';
        title.innerHTML = '<i class="fas fa-link"></i> ' + tEmbed('embed.generatedTitle', 'Chatnapping Link Generated');
        
        const description = document.createElement('p');
        description.style.cssText = 'color: #d0d0d0; margin-bottom: 20px;';
        description.textContent = tEmbed('embed.generatedSubtitle', 'Share this link or embed the chat on your website:');
        
        // Nickname display
        if (nickname && nickname.trim()) {
            const nickInfo = document.createElement('div');
            nickInfo.style.cssText = 'background: rgba(88, 101, 242, 0.15); padding: 8px 12px; border-radius: 4px; margin-bottom: 15px; font-size: 13px; color: #d0d0d0;';
            nickInfo.innerHTML = '<i class="fas fa-user"></i> <strong>' + tEmbed('embed.nicknameLabel', 'Nickname:') + '</strong> ' + nickname.replace(/</g, '&lt;').replace(/>/g, '&gt;');
            modalContent.appendChild(nickInfo);
        }
        
        // Channel display
        if (channels && channels.trim()) {
            const channelInfo = document.createElement('div');
            channelInfo.style.cssText = 'background: rgba(0, 184, 148, 0.15); padding: 8px 12px; border-radius: 4px; margin-bottom: 15px; font-size: 13px; color: #d0d0d0;';
            channelInfo.innerHTML = '<i class="fas fa-hashtag"></i> <strong>' + tEmbed('embed.channelLabel', 'Channel:') + '</strong> ' + channels.replace(/</g, '&lt;').replace(/>/g, '&gt;');
            modalContent.appendChild(channelInfo);
        }
        
        // UI Options display
        const uiInfo = document.createElement('div');
        let uiDisplay = 'Font Size: ' + fontSize + 'px, Hue: ' + hue + '°';
        if (hideTopic) uiDisplay += ', Hide Topic: ✓';
        if (hideNicklist) uiDisplay += ', Hide Nicklist: ✓';
        if (notifications) uiDisplay += ', Notifications: ✓';
        if (notificationSound) uiDisplay += ', Sound: ✓';
        uiInfo.style.cssText = 'background: rgba(243, 156, 18, 0.15); padding: 8px 12px; border-radius: 4px; margin-bottom: 15px; font-size: 13px; color: #d0d0d0;';
        uiInfo.innerHTML = '<i class="fas fa-sliders-h"></i> <strong>' + tEmbed('embed.displayLabel', 'Display Options:') + '</strong> ' + uiDisplay;
        modalContent.appendChild(uiInfo);
        
        const linkLabel = document.createElement('p');
        linkLabel.innerHTML = '<strong>' + tEmbed('embed.directLink', 'Direct Link:') + '</strong>';
        linkLabel.style.marginBottom = '5px';
        linkLabel.style.color = '#ffffff';
        
        const linkInput = document.createElement('input');
        linkInput.type = 'text';
        linkInput.value = url;
        linkInput.readOnly = true;
        linkInput.style.cssText = 'width: 100%; padding: 8px; margin-bottom: 15px; border: 1px solid #555; background: #404050; color: #ffffff; border-radius: 4px; font-size: 13px; font-family: monospace;';
        linkInput.onclick = function() { this.select(); };
        
        const embedLabel = document.createElement('p');
        embedLabel.innerHTML = '<strong>' + tEmbed('embed.embedCode', 'Embed Code (iframe):') + '</strong>';
        embedLabel.style.marginBottom = '5px';
        embedLabel.style.color = '#ffffff';
        
        const embedTextarea = document.createElement('textarea');
        embedTextarea.value = embedCode;
        embedTextarea.readOnly = true;
        embedTextarea.style.cssText = 'width: 100%; height: 100px; padding: 8px; margin-bottom: 15px; border: 1px solid #555; background: #404050; color: #ffffff; border-radius: 4px; font-family: monospace; font-size: 12px; resize: vertical;';
        embedTextarea.onclick = function() { this.select(); };
        
        const tipBox = document.createElement('div');
        tipBox.style.cssText = 'background: rgba(243, 156, 18, 0.2); border-left: 4px solid #f39c12; padding: 12px; border-radius: 4px; margin-bottom: 15px;';
        tipBox.innerHTML = '<small style="color: #d0d0d0;"><i class="fas fa-lightbulb"></i> <strong>' + tEmbed('embed.tip', 'The link includes your current display settings (font size, hue). Users can change these after joining. Test the link before embedding it on your website to ensure it works correctly.') + '</strong></small>';
        
        const buttonContainer = document.createElement('div');
        buttonContainer.style.cssText = 'text-align: right;';
        
        const copyLinkButton = document.createElement('button');
        copyLinkButton.innerHTML = '<i class="fas fa-copy"></i> ' + tEmbed('embed.copyLink', 'Copy Link');
        copyLinkButton.style.cssText = 'padding: 8px 20px; background: ' + primaryColor + '; color: white; border: none; border-radius: 4px; cursor: pointer; margin-right: 8px; transition: opacity 0.2s;';
        copyLinkButton.onmouseover = function() { this.style.opacity = '0.8'; };
        copyLinkButton.onmouseout = function() { this.style.opacity = '1'; };
        copyLinkButton.onclick = function() {
            navigator.clipboard.writeText(url).then(function() {
                copyLinkButton.innerHTML = '<i class="fas fa-check"></i> ' + tEmbed('embed.copied', 'Copied!');
                setTimeout(function() {
                    copyLinkButton.innerHTML = '<i class="fas fa-copy"></i> ' + tEmbed('embed.copyLink', 'Copy Link');
                }, 2000);
            }).catch(function() {
                linkInput.select();
                document.execCommand('copy');
                copyLinkButton.innerHTML = '<i class="fas fa-check"></i> ' + tEmbed('embed.copied', 'Copied!');
                setTimeout(function() {
                    copyLinkButton.innerHTML = '<i class="fas fa-copy"></i> ' + tEmbed('embed.copyLink', 'Copy Link');
                }, 2000);
            });
        };
        
        const copyCodeButton = document.createElement('button');
        copyCodeButton.innerHTML = '<i class="fas fa-code"></i> ' + tEmbed('embed.copyCode', 'Copy Code');
        copyCodeButton.style.cssText = 'padding: 8px 20px; background: #00b894; color: white; border: none; border-radius: 4px; cursor: pointer; margin-right: 8px; transition: opacity 0.2s;';
        copyCodeButton.onmouseover = function() { this.style.opacity = '0.8'; };
        copyCodeButton.onmouseout = function() { this.style.opacity = '1'; };
        copyCodeButton.onclick = function() {
            navigator.clipboard.writeText(embedCode).then(function() {
                copyCodeButton.innerHTML = '<i class="fas fa-check"></i> ' + tEmbed('embed.copied', 'Copied!');
                setTimeout(function() {
                    copyCodeButton.innerHTML = '<i class="fas fa-code"></i> ' + tEmbed('embed.copyCode', 'Copy Code');
                }, 2000);
            }).catch(function() {
                embedTextarea.select();
                document.execCommand('copy');
                copyCodeButton.innerHTML = '<i class="fas fa-check"></i> ' + tEmbed('embed.copied', 'Copied!');
                setTimeout(function() {
                    copyCodeButton.innerHTML = '<i class="fas fa-code"></i> ' + tEmbed('embed.copyCode', 'Copy Code');
                }, 2000);
            });
        };
        
        const closeButton = document.createElement('button');
        closeButton.innerHTML = '<i class="fas fa-times"></i> ' + tEmbed('embed.close', 'Close');
        closeButton.style.cssText = 'padding: 8px 20px; background: #555565; color: white; border: none; border-radius: 4px; cursor: pointer; transition: opacity 0.2s;';
        closeButton.onmouseover = function() { this.style.opacity = '0.8'; };
        closeButton.onmouseout = function() { this.style.opacity = '1'; };
        closeButton.onclick = function() {
            modal.remove();
        };
        
        buttonContainer.appendChild(copyLinkButton);
        buttonContainer.appendChild(copyCodeButton);
        buttonContainer.appendChild(closeButton);
        
        modalContent.appendChild(title);
        modalContent.appendChild(description);
        modalContent.appendChild(linkLabel);
        modalContent.appendChild(linkInput);
        modalContent.appendChild(embedLabel);
        modalContent.appendChild(embedTextarea);
        modalContent.appendChild(tipBox);
        modalContent.appendChild(buttonContainer);
        
        modal.appendChild(modalContent);
        document.body.appendChild(modal);
        
        modal.onclick = function(e) {
            if (e.target === modal) {
                modal.remove();
            }
        };
    }
</script>

<jsp:include page="footer.jsp"/> 
<%
    }
%>
