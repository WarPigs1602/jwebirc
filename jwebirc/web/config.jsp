<%-- 
    Document   : config
    Created on : 17.08.2024, 15:37:18
    Author     : Andreas Pschorn
--%>
<%@page contentType="text/html" pageEncoding="UTF-8" import="jakarta.servlet.ServletContext"%>
<%!
    private String param(ServletContext ctx, String name, String defaultValue) {
        String value = ctx.getInitParameter(name);
        return value != null ? value : defaultValue;
    }
%>
<%
    ServletContext ctx = application;

    String webchatSessionTimeout = param(ctx, "jwebirc.webchatSessionTimeout", "300000");
    String webchatReconnectGraceMs = param(ctx, "jwebirc.webchatReconnectGraceMs", "30000");
    String webchatPersistentConnection = param(ctx, "jwebirc.webchatPersistentConnection", "false");
    String webchatPersistentAccounts = param(ctx, "jwebirc.webchatPersistentAccounts", "");
    String customServersEnabled = param(ctx, "jwebirc.customServersEnabled", "false");
    String maxServerConnections = param(ctx, "jwebirc.maxConnections", "3");
    String maxSavedServersConfig = param(ctx, "jwebirc.maxSavedServers", "10");
    String configuredServerProfiles = param(ctx, "jwebirc.serverProfiles", "");
    String sessionTimeout = param(ctx, "jwebirc.sessionTimeout", "500");
    String webchatHost = param(ctx, "jwebirc.webchatHost", "localhost");
    String webchatBind = param(ctx, "jwebirc.webchatBind", "");
    String webchatBindIpv6 = param(ctx, "jwebirc.webchatBindIpv6", "");
    String webchatPort = param(ctx, "jwebirc.webchatPort", "6669");
    String webchatSsl = param(ctx, "jwebirc.webchatSsl", "false");
    String ircWebSocketUrl = param(ctx, "jwebirc.ircWebSocketUrl", "");
    String ircWebSocketOrigin = param(ctx, "jwebirc.ircWebSocketOrigin", "");
    String webchatServerPassword = param(ctx, "jwebirc.webchatServerPassword", "");
    String webchatIdent = param(ctx, "jwebirc.webchatIdent", "webchat");
    String webchatUser = param(ctx, "jwebirc.webchatUser", "jwebirc");
    String webchatPassword = param(ctx, "jwebirc.webchatPassword", "password");
    String webchatRealname = param(ctx, "jwebirc.webchatRealname", "https://irc.midiandmore.net/");
    String webchatNickLength = param(ctx, "jwebirc.webchatNickLength", "15");
    String webchatName = param(ctx, "jwebirc.webchatName", "jWebIRC");
    String webchatTitle = param(ctx, "jwebirc.webchatTitle", "jWebIRC - IRC Web Client");
    String ircNetworkName = param(ctx, "jwebirc.ircNetworkName", "jWebIRC");
    String ircNetworkDescription = param(ctx, "jwebirc.ircNetworkDescription", "Modern web-based IRC client");
    String ircNetworkKeywords = param(ctx, "jwebirc.ircNetworkKeywords", "IRC, WebChat, Chat, Internet Relay Chat, jWebIRC");
    String forwardedForHeader = param(ctx, "jwebirc.forwardedForHeader", "X-Forwarded-For");
    String forwardedForIps = param(ctx, "jwebirc.forwardedForIps", "127.0.0.1");
    String webircMode = param(ctx, "jwebirc.webircMode", "WEBIRC");
    String webircCgi = param(ctx, "jwebirc.webircCgi", "CGIIRC");
    String hmacTemporal = param(ctx, "jwebirc.hmacTemporal", "1337");
    String webircIncludeSecure = param(ctx, "jwebirc.webircIncludeSecure", "true");
    String saslEnabled = param(ctx, "jwebirc.saslEnabled", "true");
    String saslMechanism = param(ctx, "jwebirc.saslMechanism", "PLAIN");
    String serviceLoginEnabled = param(ctx, "jwebirc.serviceLoginEnabled", "false");
    String serviceLoginCommand = param(ctx, "jwebirc.serviceLoginCommand", "/msg NickServ IDENTIFY %ACCOUNT% %PASSWORD%");

    String captchaEnabled = param(ctx, "jwebirc.captchaEnabled", "false");
    String captchaType = param(ctx, "jwebirc.captchaType", "TURNSTILE");
    String turnstileSiteKey = param(ctx, "jwebirc.turnstileSiteKey", "1x00000000000000000000AA");
    String turnstileSecretKey = param(ctx, "jwebirc.turnstileSecretKey", "1x0000000000000000000000000000000AA");
    String recaptchaV2SiteKey = param(ctx, "jwebirc.recaptchaV2SiteKey", "6LeIxAcTAAAAAJcZVRqyHh71UMIEGNQ_MXjiZKhI");
    String recaptchaV2SecretKey = param(ctx, "jwebirc.recaptchaV2SecretKey", "6LeIxAcTAAAAAGG-vFI1TnRWxMZNFuojJ4WifJWe");
    String recaptchaV3SiteKey = param(ctx, "jwebirc.recaptchaV3SiteKey", "6LdqmCAqAAAAAJLpfQv9hGgYmHl8xT5qT3l6v8Z7");
    String recaptchaV3SecretKey = param(ctx, "jwebirc.recaptchaV3SecretKey", "6LdqmCAqAAAAAI5qX5gT7pY8xC2fV9hN4mR6wL3k");
    String recaptchaV3MinScore = param(ctx, "jwebirc.recaptchaV3MinScore", "0.5");
    String recaptchaEnterpriseEnabled = param(ctx, "jwebirc.recaptchaEnterpriseEnabled", "false");

    // Template System Configuration
    // Enable/disable custom template system
    String templateEnabled = param(ctx, "jwebirc.templateEnabled", "true");
    // Default template name (must match directory name in templates/)
    String templateDefault = param(ctx, "jwebirc.templateDefault", "dark-theme");
    // Allow users to switch templates
    String templateUserSelectable = param(ctx, "jwebirc.templateUserSelectable", "true");
    // Available templates (comma-separated list)
    String templateAvailable = param(ctx, "jwebirc.templateAvailable", "dark-theme,light-theme");
    // Template path prefix
    String templatePath = param(ctx, "jwebirc.templatePath", "templates/");
    
    // Plugin System Configuration
    // Enable/disable plugin system
    String pluginEnabled = param(ctx, "jwebirc.pluginEnabled", "false");
    // Available plugins (comma-separated list of directory names under web/plugins/)
    String pluginAvailable = param(ctx, "jwebirc.pluginAvailable", "");
    // Plugins that should be loaded automatically (comma-separated subset of pluginAvailable)
    String pluginAutoLoad = param(ctx, "jwebirc.pluginAutoLoad", "");
    // Plugin path prefix
    String pluginPath = param(ctx, "jwebirc.pluginPath", "plugins/");

    String recaptchaEnterpriseProjectId = param(ctx, "jwebirc.recaptchaEnterpriseProjectId", "your-project-id");
    String recaptchaEnterpriseSiteKey = param(ctx, "jwebirc.recaptchaEnterpriseSiteKey", "your-site-key");
    String recaptchaEnterpriseApiKey = param(ctx, "jwebirc.recaptchaEnterpriseApiKey", "your-api-key");
    String recaptchaEnterpriseMinScore = param(ctx, "jwebirc.recaptchaEnterpriseMinScore", "0.5");

    String chatnappingEnabled = param(ctx, "jwebirc.chatnappingEnabled", "true");
    String chatnappingAllowedDomains = param(ctx, "jwebirc.chatnappingAllowedDomains", "*");
    String chatnappingDefaultNick = param(ctx, "jwebirc.chatnappingDefaultNick", "Guest*");
    String chatnappingDefaultChannel = param(ctx, "jwebirc.chatnappingDefaultChannel", "#lobby");

    String historyCommandEnabled = param(ctx, "jwebirc.historyCommandEnabled", "false");
    String historyCommand = param(ctx, "jwebirc.historyCommand", "/msg HistServ HISTORY %CHANNEL% 50");
    String historyCommandDelay = param(ctx, "jwebirc.historyCommandDelay", "2000");
    String commandDelayOnJoin = param(ctx, "jwebirc.commandDelayOnJoin", "300");

    String listCommandEnabled = param(ctx, "jwebirc.listCommandEnabled", "false");

    String showStackTrace = param(ctx, "jwebirc.showStackTrace", "true");
    String errorPageStyle = param(ctx, "jwebirc.errorPageStyle", "detailed");
%>
