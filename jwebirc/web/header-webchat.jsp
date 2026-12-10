<%-- 
    Document   : header-webchat
    Created on : 17.08.2024, 13:38:44
    Author     : Andreas Pschorn
    Updated    : 31.12.2025
--%>

<%@page contentType="text/html" pageEncoding="UTF-8" trimDirectiveWhitespaces="true"%>
<%
    // Set X-Frame-Options based on chatnapping configuration
    String chatnappingEnabled = (String) session.getAttribute("chatnapping_enabled");
    String allowedDomains = (String) session.getAttribute("chatnapping_allowed_domains");
    String uiLang = (String) session.getAttribute("ui_lang");
    if (uiLang == null) {
        uiLang = "en";
    }
    boolean debugAssetsEnabled = "true".equalsIgnoreCase(application.getInitParameter("jwebirc.debugAssets"));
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
    
    if (chatnappingEnabled != null && chatnappingEnabled.equalsIgnoreCase("true")) {
        if (allowedDomains != null && !allowedDomains.equals("*")) {
            // If specific domains are configured, set Content-Security-Policy
            response.setHeader("Content-Security-Policy", "frame-ancestors 'self' " + allowedDomains.replace(",", " "));
        } else {
            // Allow all domains - remove X-Frame-Options restriction
            // Note: Content-Security-Policy frame-ancestors is more flexible
        }
    } else {
        // Chatnapping disabled - prevent framing
        response.setHeader("X-Frame-Options", "SAMEORIGIN");
    }
%>
<!DOCTYPE html>
<html lang="<%= uiLang %>" data-theme="dark">
    <head>
        <meta charset="UTF-8">
        <meta name="viewport" content="width=device-width, initial-scale=1.0, viewport-fit=cover, interactive-widget=resizes-content">
        <meta http-equiv="X-UA-Compatible" content="IE=edge">
        <meta name="apple-mobile-web-app-capable" content="yes">
        <meta name="apple-mobile-web-app-status-bar-style" content="black-translucent">
        
        <title><%= session.getAttribute("webchat_title") != null ? session.getAttribute("webchat_title") : "IRC Web Client" %></title>
        
        <!-- Meta Tags -->
        <meta name="author" content="Andreas Pschorn">
        <meta name="description" content="<%= session.getAttribute("irc_network_description") != null ? session.getAttribute("irc_network_description") : "Modern web-based IRC client" %>">
        <meta name="keywords" content="<%= session.getAttribute("irc_network_keywords") != null ? session.getAttribute("irc_network_keywords") : "IRC, WebChat, Chat, Internet Relay Chat" %>">
        <meta name="application-name" content="<%= session.getAttribute("webchat_name") != null ? session.getAttribute("webchat_name") : "jWebIRC" %>">
        <meta name="theme-color" content="#090a16">
        
        <!-- Open Graph / Social Media -->
        <meta property="og:type" content="website">
        <meta property="og:title" content="<%= session.getAttribute("webchat_title") != null ? session.getAttribute("webchat_title") : "IRC Web Client" %>">
        <meta property="og:description" content="Modern web-based IRC client">
        
        <!-- Favicon -->
        <link rel="icon" type="image/svg+xml" href="file/logo.svg">
        <link rel="icon" type="image/png" sizes="32x32" href="file/favicon-32x32.png">
        <link rel="shortcut icon" href="file/favicon.ico">
        
        <!-- Stylesheets -->
        <link rel="preload" href="<%= debugAssetsEnabled ? "file/style.css" : "file/bundles/chat.bundle.min.css" + bundleQuery %>" as="style">
        <% if (!debugAssetsEnabled) { %>
        <link rel="stylesheet" media="screen" href="file/bundles/chat.bundle.min.css<%= bundleQuery %>" type="text/css">
        <% } else { %>
        <link rel="stylesheet" href="file/bootstrap/css/bootstrap.min.css" type="text/css">
        <link rel="stylesheet" media="screen" href="file/style.css" type="text/css">
        <link rel="stylesheet" media="screen" href="file/jwebirc3.css" type="text/css">
        <% } %>
        <% if ("true".equalsIgnoreCase((String) session.getAttribute("template_enabled"))) { %>
        <link rel="stylesheet" href="<%= session.getAttribute("template_css_path") %>" type="text/css" data-template="custom">
        <% } %>
        <%@include file="plugin-head.jsp"%>
        
        <!-- Icons -->
        <link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.5.1/css/all.min.css" integrity="sha512-DTOQO9RWCH3ppGqcWaEA1BIZOC6xxalwEsw9c2QQeAIftl+Vegovlnee1c9QX4TctnWMn13TZye+giMm8e2LwA==" crossorigin="anonymous" referrerpolicy="no-referrer">
        
        <!-- Scripts -->
        <script>window.jwebircLang = "<%= uiLang %>";</script>
        <% if (!debugAssetsEnabled) { %>
        <script src="file/bundles/chat-head.bundle.min.js<%= bundleQuery %>"></script>
        <% } else { %>
        <script src="file/jquery.js"></script>
        <script src="file/i18n.js"></script>
        <script src="file/emoji.js"></script>
        <% } %>
        
        <style>
            /* Loading Animation */
            .loading-screen {
                position: fixed;
                top: 0;
                left: 0;
                width: 100%;
                height: 100%;
                background: var(--background-main);
                display: flex;
                flex-direction: column;
                align-items: center;
                justify-content: center;
                gap: 20px;
                z-index: 9999;
                transition: opacity 0.5s ease;
            }
            
            .loading-screen.hidden {
                opacity: 0;
                pointer-events: none;
            }
            
            .loading-content {
                display: flex;
                flex-direction: column;
                align-items: center;
                gap: 20px;
            }
            
            .loading-spinner {
                width: 50px;
                height: 50px;
                border: 4px solid rgba(255, 255, 255, 0.1);
                border-top-color: var(--primary-color);
                border-radius: 50%;
                animation: spin 1s linear infinite;
            }
            
            .loading-text {
                color: var(--text-primary);
                font-size: 16px;
                font-weight: 500;
                text-align: center;
            }
            
            @keyframes spin {
                to { transform: rotate(360deg); }
            }
            
            /* Mobile Keyboard Support */
            @media (max-width: 768px) {
                html, body {
                    position: fixed;
                    width: 100%;
                    height: 100%;
                }
                
                .chat-container {
                    height: 100dvh !important;
                }
            }
        </style>
    </head>
    <body>
        <div class="loading-screen" id="loadingScreen">
            <div class="loading-content">
                <div class="loading-spinner"></div>
                <div class="loading-text" id="loadingText" data-i18n="chat.loading">Connecting to IRC...</div>
            </div>
        </div>
        <script>
            // Update loading text with nickname when available
            (function() {
                const loadingText = document.getElementById('loadingText');
                if (!loadingText) return;
                const translate = window.jwebircTranslate || function(key, replacements) {
                    if (key === 'chat.loadingAs' && replacements && replacements.nick) {
                        return 'Connecting to IRC as ' + replacements.nick + '...';
                    }
                    if (key === 'chat.loading') {
                        return 'Connecting to IRC...';
                    }
                    return key;
                };
                if (typeof window.user !== 'undefined' && window.user) {
                    loadingText.textContent = translate('chat.loadingAs', { nick: window.user });
                } else {
                    loadingText.textContent = translate('chat.loading');
                }
            })();
        </script>