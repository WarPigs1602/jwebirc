package net.midiandmore.jwebirc;

import jakarta.servlet.ServletContext;
import jakarta.servlet.http.HttpSession;
import java.io.IOException;
import java.lang.reflect.Field;
import java.lang.reflect.Method;
import java.lang.reflect.Proxy;
import java.net.InetAddress;
import java.util.HashMap;
import java.util.Map;

public class CustomIrcServerTest {
    public static void main(String[] args) throws Exception {
        CustomIrcServer server = new CustomIrcServer("IRC.Example.COM", "6697", true);
        check(server.host().equals("irc.example.com") && server.port() == 6697 && server.tls(), "Valid server");
        invalid(null, "6697");
        invalid("", "6697");
        invalid("example.com/path", "6697");
        invalid("fe80::1%eth0", "6697");
        invalid("example.com", null);
        invalid("example.com", "0");
        invalid("example.com", "65536");
        invalid("example.com", "abc");

        for (String address : new String[] {
                "0.1.2.3", "10.1.2.3", "100.64.0.1", "127.0.0.1", "169.254.1.1",
                "172.16.0.1", "192.168.1.1", "192.0.0.1", "192.0.2.1",
                "192.88.99.1", "198.18.0.1", "198.51.100.1", "203.0.113.1",
                "224.0.0.1", "240.0.0.1", "::", "::1", "::ffff:127.0.0.1",
                "fc00::1", "fe80::1", "ff00::1", "2001:db8::1", "2001::1",
                "2002::1", "3fff::1"
        }) {
            check(!CustomIrcServer.isPublic(InetAddress.getByName(address)), "Blocked address " + address);
        }
        for (String address : new String[] {"1.1.1.1", "8.8.8.8", "172.32.0.1", "2606:4700:4700::1111"}) {
            check(CustomIrcServer.isPublic(InetAddress.getByName(address)), "Public address " + address);
        }
        InetAddress publicAddress = InetAddress.getByName("1.1.1.1");
        InetAddress privateAddress = InetAddress.getByName("127.0.0.1");
        CustomIrcServer.validateAddresses(new InetAddress[] {publicAddress});
        rejectsAddresses(new InetAddress[] {});
        rejectsAddresses(new InetAddress[] {publicAddress, privateAddress});
        try {
            new CustomIrcServer("127.0.0.1", "6667", false).connect();
            throw new AssertionError("Connected to loopback");
        } catch (IOException expected) {
            check(expected.getMessage().contains("non-public"), "Loopback rejected before connecting");
        }
        testSessionConfiguration();
        System.out.println("CustomIrcServerTest passed");
    }

    private static void testSessionConfiguration() throws Exception {
        Map<String, Object> values = new HashMap<>();
        values.put("webchat_host", "default.example");
        values.put("webchat_port", "6667");
        values.put("webchat_server_password", "server-secret");
        values.put("webchat_password", "webirc-secret");
        values.put("webchat_mode", "WEBIRC");
        values.put("webchat_cgi", "cgi-secret");
        values.put("irc_websocket_url", "wss://default.example");
        values.put("irc_websocket_origin", "https://default.example");
        values.put("custom_irc_server", "true");
        values.put("custom_irc_host", "irc.example");
        values.put("custom_irc_port", 6697);
        values.put("custom_irc_tls", true);
        String[] enabled = {"true"};
        ServletContext context = (ServletContext) Proxy.newProxyInstance(
                ServletContext.class.getClassLoader(), new Class<?>[] {ServletContext.class},
                (proxy, method, args) -> method.getName().equals("getInitParameter") ? enabled[0] : null);
        HttpSession session = (HttpSession) Proxy.newProxyInstance(
                HttpSession.class.getClassLoader(), new Class<?>[] {HttpSession.class},
                (proxy, method, args) -> {
                    if (method.getName().equals("getAttribute")) return values.get(args[0]);
                    if (method.getName().equals("getServletContext")) return context;
                    return null;
                });
        Webchat webchat = new Webchat();
        webchat.setHttpSession(session);
        Method load = Webchat.class.getDeclaredMethod("loadWebchatConfig");
        load.setAccessible(true);
        Object config = load.invoke(webchat);
        check(config != null && field(config, "host").equals("irc.example"), "Custom host");
        check(field(config, "port").equals(6697) && field(config, "ssl").equals(true), "Custom port and TLS");
        for (String name : new String[] {"serverPassword", "password", "webircMode", "webircCgi",
                "ircWebSocketUrl", "ircWebSocketOrigin"}) {
            check(field(config, name).equals(""), "Custom server must not use " + name);
        }
        enabled[0] = "false";
        check(load.invoke(webchat) == null, "Disabled custom server fails closed");
        enabled[0] = "true";
        values.remove("custom_irc_port");
        check(load.invoke(webchat) == null, "Invalid custom session fails closed");
        values.put("custom_irc_server", "false");
        config = load.invoke(webchat);
        check(field(config, "host").equals("default.example"), "Default host unchanged");
        check(field(config, "serverPassword").equals("server-secret"), "Default PASS unchanged");
        check(field(config, "webircMode").equals("WEBIRC"), "Default WEBIRC unchanged");
        check(field(config, "ircWebSocketUrl").equals("wss://default.example"), "Default WebSocket unchanged");
    }

    private static Object field(Object config, String name) throws Exception {
        Field field = config.getClass().getDeclaredField(name);
        field.setAccessible(true);
        return field.get(config);
    }

    private static void invalid(String host, String port) {
        try {
            new CustomIrcServer(host, port, true);
            throw new AssertionError("Invalid server accepted");
        } catch (IllegalArgumentException expected) {
            // Expected.
        }
    }

    private static void rejectsAddresses(InetAddress[] addresses) throws IOException {
        try {
            CustomIrcServer.validateAddresses(addresses);
            throw new AssertionError("Invalid address list accepted");
        } catch (IOException expected) {
            // Expected.
        }
    }

    private static void check(boolean value, String message) {
        if (!value) {
            throw new AssertionError(message);
        }
    }
}
