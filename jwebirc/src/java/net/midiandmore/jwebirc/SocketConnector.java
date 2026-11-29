package net.midiandmore.jwebirc;

import java.io.IOException;
import java.net.Inet4Address;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.Socket;

final class SocketConnector {
    private SocketConnector() {}

    static InetAddress selectLocalAddress(InetAddress remoteAddress, String bind, String bindIpv6)
            throws IOException {
        String selectedBind = remoteAddress.getAddress().length == 16
                && bindIpv6 != null && !bindIpv6.isBlank() ? bindIpv6 : bind;
        return selectedBind == null || selectedBind.isBlank()
                ? null : InetAddress.getByName(selectedBind.trim());
    }

    static Socket connect(InetAddress remoteAddress, int port, InetAddress localAddress) throws IOException {
        if (localAddress != null
                && (localAddress instanceof Inet4Address) != (remoteAddress instanceof Inet4Address)) {
            throw new IOException("Local bind address and IRC server address use different IP versions");
        }
        Socket socket = new Socket();
        try {
            if (localAddress != null) {
                socket.bind(new InetSocketAddress(localAddress, 0));
            }
            socket.connect(new InetSocketAddress(remoteAddress, port), 10000);
            return socket;
        } catch (IOException ex) {
            try {
                socket.close();
            } catch (IOException closeEx) {
                ex.addSuppressed(closeEx);
            }
            throw ex;
        }
    }
}
