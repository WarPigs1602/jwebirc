package net.midiandmore.jwebirc;

import java.io.IOException;
import java.net.InetAddress;
import java.net.Socket;
import javax.net.ssl.SSLParameters;
import javax.net.ssl.SSLSocket;
import javax.net.ssl.SSLSocketFactory;

/** Validates and connects user-selected IRC servers without allowing internal destinations. */
public final class CustomIrcServer {
    private final String host;
    private final int port;
    private final boolean tls;

    public CustomIrcServer(String host, String port, boolean tls) {
        if (host == null || host.isBlank() || host.length() > 253
                || !host.matches("[A-Za-z0-9.:-]+")) {
            throw new IllegalArgumentException("Invalid IRC server host");
        }
        try {
            this.port = Integer.parseInt(port);
        } catch (NumberFormatException ex) {
            throw new IllegalArgumentException("Invalid IRC server port", ex);
        }
        if (this.port < 1 || this.port > 65535) {
            throw new IllegalArgumentException("Invalid IRC server port");
        }
        this.host = host.toLowerCase(java.util.Locale.ROOT);
        this.tls = tls;
    }

    public String host() {
        return host;
    }

    public int port() {
        return port;
    }

    public boolean tls() {
        return tls;
    }

    Socket connect() throws IOException {
        return connect(null, null);
    }

    Socket connect(String bindAddress) throws IOException {
        return connect(bindAddress, null);
    }

    Socket connect(String bindAddress, String bindIpv6) throws IOException {
        return connect(bindAddress, bindIpv6, null);
    }

    Socket connect(String bindAddress, String bindIpv6, OidentdBridge.Binding ident) throws IOException {
        InetAddress[] addresses = InetAddress.getAllByName(host);
        validateAddresses(addresses);
        IOException failure = null;
        boolean hasCompatibleAddress = false;
        for (InetAddress address : addresses) {
            InetAddress localAddress = SocketConnector.selectLocalAddress(address, bindAddress, bindIpv6);
            if (localAddress != null
                    && (localAddress.getAddress().length == 4) != (address.getAddress().length == 4)) {
                continue;
            }
            hasCompatibleAddress = true;
            Socket socket = null;
            try {
                socket = SocketConnector.connect(address, port, localAddress, ident);
                if (!tls) {
                    return socket;
                }
                socket.setSoTimeout(10000);
                SSLSocketFactory factory = (SSLSocketFactory) SSLSocketFactory.getDefault();
                SSLSocket secure = (SSLSocket) factory.createSocket(socket, host, port, true);
                SSLParameters parameters = secure.getSSLParameters();
                parameters.setEndpointIdentificationAlgorithm("HTTPS");
                secure.setSSLParameters(parameters);
                secure.startHandshake();
                secure.setSoTimeout(0);
                return secure;
            } catch (IOException ex) {
                if (ident != null) {
                    ident.close();
                }
                if (socket != null) {
                    try {
                        socket.close();
                    } catch (IOException closeEx) {
                        ex.addSuppressed(closeEx);
                    }
                }
                failure = ex;
            }
        }
        if (!hasCompatibleAddress) {
            throw new IOException("IRC server has no address compatible with the configured local bind addresses");
        }
        throw new IOException("Could not connect to the selected IRC server", failure);
    }

    static void validateAddresses(InetAddress[] addresses) throws IOException {
        if (addresses.length == 0) {
            throw new IOException("IRC server did not resolve to an address");
        }
        for (InetAddress address : addresses) {
            if (!isPublic(address)) {
                throw new IOException("IRC server resolves to a non-public address");
            }
        }
    }

    static boolean isPublic(InetAddress address) {
        byte[] b = address.getAddress();
        if (b.length == 4) {
            int a = b[0] & 255;
            int c = b[1] & 255;
            int d = b[2] & 255;
            return a != 0 && a != 10 && a != 127 && a < 224
                    && !(a == 100 && c >= 64 && c <= 127)
                    && !(a == 169 && c == 254)
                    && !(a == 172 && c >= 16 && c <= 31)
                    && !(a == 192 && c == 168)
                    && !(a == 192 && c == 0 && (d == 0 || d == 2))
                    && !(a == 192 && c == 88 && d == 99)
                    && !(a == 198 && (c == 18 || c == 19 || (c == 51 && d == 100)))
                    && !(a == 203 && c == 0 && d == 113);
        }
        if (b.length != 16 || (b[0] & 0xe0) != 0x20) {
            return false;
        }
        int first = b[0] & 255;
        int second = b[1] & 255;
        int third = b[2] & 255;
        int fourth = b[3] & 255;
        return !(first == 0x20 && second == 0x01 && third <= 1)
                && !(first == 0x20 && second == 0x01 && third == 0x0d && fourth == 0xb8)
                && !(first == 0x20 && second == 0x02)
                && !(first == 0x3f && second == 0xff && (third & 0xf0) == 0);
    }
}
