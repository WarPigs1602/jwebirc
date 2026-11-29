package net.midiandmore.jwebirc;

import java.io.ByteArrayOutputStream;
import java.io.BufferedReader;
import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.io.OutputStream;
import java.net.ServerSocket;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.Base64;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.TimeUnit;

public class IrcWebSocketTest {
    public static void main(String[] args) throws Exception {
        exchange();
        rejectMissingProtocol();
        rejectMultipleLines();
        closeUnblocksReader();
        rejectInvalidUrl();
        tlsHandshakeFailure();
        parserRegistration(true);
        parserRegistration(false);
        System.out.println("IrcWebSocketTest passed");
    }

    private static void tlsHandshakeFailure() throws Exception {
        try (ServerSocket server = new ServerSocket(0)) {
            CompletableFuture<Void> peer = CompletableFuture.runAsync(() -> {
                try (Socket client = server.accept()) {
                    client.setSoTimeout(5000);
                    check(client.getInputStream().read() == 0x16, "TLS client hello");
                    client.getOutputStream().write(new byte[]{0x15, 0x03, 0x03, 0, 2, 2, 40});
                    client.getOutputStream().flush();
                } catch (IOException ex) {
                    throw new RuntimeException(ex);
                }
            });
            try {
                IrcWebSocket.connect("wss://localhost:" + server.getLocalPort(), "");
                throw new AssertionError("TLS handshake failure accepted");
            } catch (IOException expected) {
                check(expected.getMessage().contains("TLS handshake failed"), "TLS error diagnosis");
                check(expected.getMessage().contains("trust store"), "trust store guidance");
            }
            peer.get(5, TimeUnit.SECONDS);
        }
    }

    private static void parserRegistration(boolean websocket) throws Exception {
        try (ServerSocket server = new ServerSocket(0)) {
            CompletableFuture<Void> peer = CompletableFuture.runAsync(() -> {
                try (Socket client = server.accept()) {
                    client.setSoTimeout(5000);
                    BufferedReader reader = null;
                    if (websocket) {
                        handshake(client, true);
                    } else {
                        reader = new BufferedReader(new InputStreamReader(client.getInputStream(), StandardCharsets.UTF_8));
                    }
                    for (String expected : new String[] {
                            "WEBIRC secret gateway host.example 192.0.2.1",
                            "CAP LS 302", "NICK tester", "USER ident 0 * :Real Name" }) {
                        String actual = websocket ? readFrame(client.getInputStream()) : reader.readLine();
                        check(expected.equals(actual), "registration: " + actual);
                    }
                    if (websocket) {
                        writeFrame(client.getOutputStream(), 0x81, ":server 001 tester :Welcome");
                    } else {
                        client.getOutputStream().write(":server 001 tester :Welcome\r\n".getBytes(StandardCharsets.UTF_8));
                        client.getOutputStream().flush();
                    }
                    String quit = websocket ? readFrame(client.getInputStream()) : reader.readLine();
                    check("QUIT :bye".equals(quit), "logout: " + quit);
                } catch (Exception ex) {
                    throw new RuntimeException(ex);
                }
            });
            IrcParser parser = new IrcParser("127.0.0.1", server.getLocalPort(), false,
                    "", "ident", "gateway", "secret", "webirc", "", "1337",
                    websocket ? url(server, "/") : "", "");
            parser.setHostname("host.example");
            parser.setIp("192.0.2.1");
            parser.setRealname("Real Name");
            parser.handshake("tester");
            check(":server 001 tester :Welcome".equals(parser.readLine()), "parser receives IRC line");
            parser.logout("bye");
            peer.get(5, TimeUnit.SECONDS);
        }
    }

    private static void exchange() throws Exception {
        try (ServerSocket server = new ServerSocket(0)) {
            CompletableFuture<Void> peer = CompletableFuture.runAsync(() -> {
                try (Socket client = server.accept()) {
                    client.setSoTimeout(5000);
                    String headers = handshake(client, true);
                    check(headers.contains("GET /irc?network=test HTTP/1.1"), "URL path and query");
                    check(headers.toLowerCase().contains("origin: https://chat.example"), "Origin header");
                    check(headers.toLowerCase().contains("sec-websocket-protocol: text.ircv3.net"), "IRCv3 subprotocol");
                    check(readFrame(client.getInputStream()).equals("PRIVMSG #test :Grüße"), "one UTF-8 line without CRLF");
                    writeFrame(client.getOutputStream(), 0x01, "PING ");
                    writeFrame(client.getOutputStream(), 0x80, ":cookie");
                    writeFrame(client.getOutputStream(), 0x89, "keepalive");
                    check(readFrame(client.getInputStream()).equals("keepalive"), "WebSocket pong");
                    writeFrame(client.getOutputStream(), 0x88, "");
                } catch (Exception ex) {
                    throw new RuntimeException(ex);
                }
            });
            IrcWebSocket ws = IrcWebSocket.connect(url(server, "/irc?network=test"), "https://chat.example");
            ws.send("PRIVMSG #test :Grüße");
            check("PING :cookie".equals(ws.readLine()), "fragmented message");
            check(ws.readLine() == null, "normal close");
            ws.close();
            peer.get(5, TimeUnit.SECONDS);
        }
    }

    private static void rejectInvalidUrl() throws Exception {
        try {
            IrcWebSocket.connect("https://irc.example/", "");
            throw new AssertionError("Invalid scheme accepted");
        } catch (IOException expected) {
            check(expected.getMessage().contains("Invalid"), "invalid URL error");
        }
    }

    private static void rejectMissingProtocol() throws Exception {
        try (ServerSocket server = new ServerSocket(0)) {
            CompletableFuture<Void> peer = CompletableFuture.runAsync(() -> {
                try (Socket client = server.accept()) {
                    handshake(client, false);
                } catch (Exception ex) {
                    throw new RuntimeException(ex);
                }
            });
            try {
                IrcWebSocket.connect(url(server, "/"), "");
                throw new AssertionError("Missing subprotocol accepted");
            } catch (IOException expected) {
                check(expected.getMessage().contains("negotiate"), "subprotocol error");
            }
            peer.get(5, TimeUnit.SECONDS);
        }
    }

    private static void rejectMultipleLines() throws Exception {
        try (ServerSocket server = new ServerSocket(0)) {
            CompletableFuture<Void> peer = CompletableFuture.runAsync(() -> {
                try (Socket client = server.accept()) {
                    handshake(client, true);
                    writeFrame(client.getOutputStream(), 0x81, "PING :one\r\nPING :two");
                } catch (Exception ex) {
                    throw new RuntimeException(ex);
                }
            });
            IrcWebSocket ws = IrcWebSocket.connect(url(server, "/"), "");
            try {
                ws.readLine();
                throw new AssertionError("Multiple lines accepted");
            } catch (IOException expected) {
                check(expected.getMessage().contains("line break"), "invalid framing error");
            } finally {
                ws.close();
            }
            peer.get(5, TimeUnit.SECONDS);
        }
    }

    private static void closeUnblocksReader() throws Exception {
        try (ServerSocket server = new ServerSocket(0)) {
            CompletableFuture<Void> peer = CompletableFuture.runAsync(() -> {
                try (Socket client = server.accept()) {
                    client.setSoTimeout(5000);
                    handshake(client, true);
                    readFrame(client.getInputStream());
                } catch (Exception ex) {
                    throw new RuntimeException(ex);
                }
            });
            IrcWebSocket ws = IrcWebSocket.connect(url(server, "/"), "");
            CompletableFuture<String> reader = CompletableFuture.supplyAsync(() -> {
                try {
                    return ws.readLine();
                } catch (IOException ex) {
                    throw new RuntimeException(ex);
                }
            });
            ws.close();
            check(reader.get(5, TimeUnit.SECONDS) == null, "close unblocks read");
            peer.get(5, TimeUnit.SECONDS);
        }
    }

    private static String url(ServerSocket server, String path) {
        return "ws://127.0.0.1:" + server.getLocalPort() + path;
    }

    private static String handshake(Socket client, boolean protocol) throws Exception {
        InputStream input = client.getInputStream();
        ByteArrayOutputStream request = new ByteArrayOutputStream();
        while (!request.toString(StandardCharsets.US_ASCII).endsWith("\r\n\r\n")) {
            int b = input.read();
            if (b < 0 || request.size() > 8192) {
                throw new IOException("Incomplete handshake");
            }
            request.write(b);
        }
        String headers = request.toString(StandardCharsets.US_ASCII);
        String key = null;
        for (String line : headers.split("\r\n")) {
            if (line.toLowerCase().startsWith("sec-websocket-key:")) {
                key = line.substring(line.indexOf(':') + 1).trim();
            }
        }
        check(key != null, "WebSocket key");
        String accept = Base64.getEncoder().encodeToString(MessageDigest.getInstance("SHA-1")
                .digest((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").getBytes(StandardCharsets.US_ASCII)));
        String response = "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
                + "Sec-WebSocket-Accept: " + accept + "\r\n"
                + (protocol ? "Sec-WebSocket-Protocol: text.ircv3.net\r\n" : "") + "\r\n";
        client.getOutputStream().write(response.getBytes(StandardCharsets.US_ASCII));
        client.getOutputStream().flush();
        return headers;
    }

    private static void writeFrame(OutputStream output, int opcode, String text) throws IOException {
        byte[] bytes = text.getBytes(StandardCharsets.UTF_8);
        output.write(opcode);
        output.write(bytes.length);
        output.write(bytes);
        output.flush();
    }

    private static String readFrame(InputStream input) throws IOException {
        int opcode = input.read();
        int length = input.read();
        if (opcode < 0 || length < 0 || (length & 0x80) == 0 || (length & 0x7f) >= 126) {
            throw new IOException("Invalid client frame");
        }
        byte[] mask = input.readNBytes(4);
        byte[] data = input.readNBytes(length & 0x7f);
        for (int i = 0; i < data.length; i++) {
            data[i] ^= mask[i % 4];
        }
        return new String(data, StandardCharsets.UTF_8);
    }

    private static void check(boolean condition, String message) {
        if (!condition) {
            throw new AssertionError(message);
        }
    }
}
