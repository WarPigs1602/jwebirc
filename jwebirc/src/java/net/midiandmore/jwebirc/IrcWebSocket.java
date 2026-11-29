package net.midiandmore.jwebirc;

import java.io.IOException;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.WebSocket;
import java.nio.ByteBuffer;
import java.time.Duration;
import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.CompletionException;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;
import java.util.logging.Level;
import java.util.logging.Logger;
import javax.net.ssl.SSLHandshakeException;

final class IrcWebSocket implements WebSocket.Listener {
    private static final String PROTOCOL = "text.ircv3.net";
    private static final int MAX_MESSAGE_LENGTH = 16384;
    private static final HttpClient CLIENT = HttpClient.newBuilder()
            .connectTimeout(Duration.ofSeconds(10)).build();
    private final ArrayBlockingQueue<Event> events = new ArrayBlockingQueue<>(1024);
    private final StringBuilder fragments = new StringBuilder();
    private WebSocket socket;
    private boolean ended;

    private record Event(String line, IOException error) {}

    static IrcWebSocket connect(String url, String origin) throws IOException {
        URI uri;
        try {
            uri = URI.create(url);
            if (!("ws".equalsIgnoreCase(uri.getScheme()) || "wss".equalsIgnoreCase(uri.getScheme()))
                    || uri.getHost() == null || uri.getUserInfo() != null || uri.getFragment() != null) {
                throw new IllegalArgumentException("Expected a ws:// or wss:// URL without user info or fragment");
            }
        } catch (IllegalArgumentException ex) {
            throw new IOException("Invalid IRC WebSocket URL", ex);
        }
        IrcWebSocket connection = new IrcWebSocket();
        CompletableFuture<WebSocket> pending = null;
        try {
            WebSocket.Builder builder = CLIENT.newWebSocketBuilder()
                    .connectTimeout(Duration.ofSeconds(10)).subprotocols(PROTOCOL);
            if (origin != null && !origin.isBlank()) {
                builder.header("Origin", origin.trim());
            }
            pending = builder.buildAsync(uri, connection);
            connection.socket = pending.get(10, TimeUnit.SECONDS);
            if (!PROTOCOL.equals(connection.socket.getSubprotocol())) {
                connection.socket.abort();
                throw new IOException("IRC WebSocket server did not negotiate " + PROTOCOL);
            }
            return connection;
        } catch (InterruptedException ex) {
            if (pending != null) {
                pending.cancel(true);
            }
            Thread.currentThread().interrupt();
            throw new IOException("IRC WebSocket connection interrupted", ex);
        } catch (TimeoutException ex) {
            if (pending != null) {
                pending.cancel(true);
            }
            throw new IOException("IRC WebSocket connection timed out", ex);
        } catch (ExecutionException ex) {
            if (ex.getCause() instanceof SSLHandshakeException) {
                throw new IOException("IRC WebSocket TLS handshake failed; check the certificate chain, JVM trust store and URL hostname", ex);
            }
            throw new IOException("IRC WebSocket connection failed", ex);
        } catch (IllegalArgumentException ex) {
            throw new IOException("IRC WebSocket connection failed", ex);
        }
    }

    @Override
    public void onOpen(WebSocket webSocket) {
        webSocket.request(1);
    }

    @Override
    public CompletionStage<?> onText(WebSocket webSocket, CharSequence data, boolean last) {
        if (data.length() > MAX_MESSAGE_LENGTH - fragments.length()) {
            fail(webSocket, new IOException("IRC WebSocket message is too long"));
            return null;
        }
        fragments.append(data);
        if (last) {
            String line = fragments.toString();
            fragments.setLength(0);
            if (line.indexOf('\r') >= 0 || line.indexOf('\n') >= 0) {
                fail(webSocket, new IOException("IRC WebSocket message contains a line break"));
            } else if (!events.offer(new Event(line, null))) {
                fail(webSocket, new IOException("IRC WebSocket receive queue is full"));
            } else {
                webSocket.request(1);
            }
        } else {
            webSocket.request(1);
        }
        return null;
    }

    @Override
    public CompletionStage<?> onBinary(WebSocket webSocket, ByteBuffer data, boolean last) {
        fail(webSocket, new IOException("Unexpected binary IRC WebSocket message"));
        return null;
    }

    @Override
    public CompletionStage<?> onClose(WebSocket webSocket, int statusCode, String reason) {
        if (statusCode == WebSocket.NORMAL_CLOSURE || statusCode == 1005) {
            finish(null);
        } else {
            finish(new IOException("IRC WebSocket closed: " + statusCode + " " + reason));
        }
        return null;
    }

    @Override
    public void onError(WebSocket webSocket, Throwable error) {
        finish(new IOException("IRC WebSocket error", error));
    }

    private void fail(WebSocket webSocket, IOException error) {
        finish(error);
        webSocket.abort();
    }

    private synchronized void finish(IOException error) {
        if (!ended) {
            ended = true;
            if (!events.offer(new Event(null, error))) {
                events.clear();
                events.offer(new Event(null, error != null ? error : new IOException("IRC WebSocket receive queue is full")));
            }
        }
    }

    String readLine() throws IOException {
        try {
            Event event = events.take();
            if (event.error() != null) {
                throw event.error();
            }
            return event.line();
        } catch (InterruptedException ex) {
            Thread.currentThread().interrupt();
            throw new IOException("Interrupted while reading IRC WebSocket", ex);
        }
    }

    synchronized void send(String line) throws IOException {
        if (ended) {
            throw new IOException("IRC WebSocket is closed");
        }
        if (line.indexOf('\r') >= 0 || line.indexOf('\n') >= 0) {
            IOException error = new IOException("IRC WebSocket message contains a line break");
            fail(socket, error);
            throw error;
        }
        try {
            socket.sendText(line, true).orTimeout(10, TimeUnit.SECONDS).join();
        } catch (CompletionException ex) {
            IOException error = new IOException("Failed to send IRC WebSocket message", ex);
            fail(socket, error);
            throw error;
        }
    }

    void close() {
        finish(null);
        if (socket != null) {
            socket.sendClose(WebSocket.NORMAL_CLOSURE, "").orTimeout(2, TimeUnit.SECONDS)
                    .whenComplete((ignored, error) -> {
                        if (error != null) {
                            Logger.getLogger(IrcWebSocket.class.getName()).log(Level.FINE, "IRC WebSocket close failed", error);
                        }
                        socket.abort();
                    });
        }
    }
}
