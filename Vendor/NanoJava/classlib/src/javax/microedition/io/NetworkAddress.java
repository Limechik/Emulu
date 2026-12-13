package javax.microedition.io;

import java.io.IOException;
import java.io.InterruptedIOException;
import nanojava.Sockets;

final class NetworkAddress {
    final String host;
    final int port;

    private NetworkAddress(String host, int port) {
        this.host = host;
        this.port = port;
    }

    static NetworkAddress parse(String uri, boolean allowLocal) {
        if (uri == null) throw new NullPointerException();
        int separator = uri.indexOf("://");
        if (separator <= 0) throw new IllegalArgumentException("Invalid network URL");
        String endpoint = uri.substring(separator + 3);
        if (endpoint.length() == 0 && allowLocal) return new NetworkAddress("", 0);
        int colon = endpoint.lastIndexOf(':');
        if (colon < 0 || colon == endpoint.length() - 1) {
            throw new IllegalArgumentException("Missing network port");
        }
        String host = endpoint.substring(0, colon);
        if (host.startsWith("[") && host.endsWith("]")) {
            host = host.substring(1, host.length() - 1);
            if (host.indexOf(':') < 0) throw new IllegalArgumentException("Invalid IPv6 address");
        } else if (host.indexOf(':') >= 0) {
            throw new IllegalArgumentException("IPv6 addresses require brackets");
        }
        if (host.length() >= 256 || host.indexOf('/') >= 0 || host.indexOf('[') >= 0 ||
                host.indexOf(']') >= 0 || host.indexOf('@') >= 0 || host.indexOf('?') >= 0 ||
                host.indexOf('#') >= 0 || (!allowLocal && host.length() == 0)) {
            throw new IllegalArgumentException("Invalid network host");
        }
        for (int i = 0; i < host.length(); i++) {
            if (host.charAt(i) <= ' ') throw new IllegalArgumentException("Invalid network host");
        }
        int port = 0;
        for (int i = colon + 1; i < endpoint.length(); i++) {
            int digit = endpoint.charAt(i) - '0';
            if (digit < 0 || digit > 9 || port > 6553) throw new IllegalArgumentException("Invalid network port");
            port = 10 * port + digit;
        }
        if (port > 65535 || (host.length() != 0 && port == 0)) {
            throw new IllegalArgumentException("Invalid network port");
        }
        return new NetworkAddress(host, port);
    }

    String datagramURL() {
        return "datagram://" + (host.indexOf(':') < 0 ? host : "[" + host + "]") + ":" + port;
    }

    int connect(boolean tcp) throws IOException {
        int handle = checked(Sockets.resolve(host, port, tcp));
        try {
            long deadline = deadline(true);
            int result;
            while ((result = Sockets.poll(handle)) == Sockets.AGAIN) waitForIO(deadline);
            checked(result);
            return handle;
        } catch (IOException e) {
            Sockets.close(handle);
            throw e;
        }
    }

    static int checked(int result) throws IOException {
        if (result < 0) throw new IOException(Sockets.message(result));
        return result;
    }

    static long deadline(boolean timed) {
        return timed ? System.currentTimeMillis() + 15000L : 0;
    }

    static void waitForIO(long deadline) throws InterruptedIOException {
        if (deadline != 0 && System.currentTimeMillis() >= deadline) {
            throw new InterruptedIOException("Network operation timed out");
        }
        try {
            Thread.sleep(15);
        } catch (InterruptedException interrupted) {
            throw new InterruptedIOException("Network operation interrupted");
        }
    }

    static void checkRange(byte[] bytes, int offset, int length) {
        if (bytes == null) throw new NullPointerException();
        if (offset < 0 || length < 0 || offset > bytes.length - length) throw new IndexOutOfBoundsException();
    }
}
