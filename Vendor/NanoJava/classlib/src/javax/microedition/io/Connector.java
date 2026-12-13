package javax.microedition.io;

import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;

/** Opens network connections and resources packaged in the MIDlet JAR. */
public class Connector {
    public static final int READ = 1;
    public static final int WRITE = 2;
    public static final int READ_WRITE = 3;

    private Connector() {
    }

    public static Connection open(String name) throws IOException {
        return open(name, READ_WRITE, false);
    }

    public static Connection open(String name, int mode) throws IOException {
        return open(name, mode, false);
    }

    public static Connection open(String name, int mode, boolean timeouts) throws IOException {
        if (name == null) {
            throw new IllegalArgumentException("null name");
        }
        if (mode != READ && mode != WRITE && mode != READ_WRITE) {
            throw new IllegalArgumentException("invalid mode");
        }
        String lower = name.toLowerCase();
        if (lower.startsWith("http://") || lower.startsWith("https://")) {
            return new PlatformHttpConnection(name, mode);
        }
        if (lower.startsWith("socket://") || lower.startsWith("serversocket://")) {
            NetworkAddress address = NetworkAddress.parse(name, true);
            if (address.host.length() == 0) return new PlatformListener(address.port, mode, timeouts);
            if (lower.startsWith("serversocket://")) throw new IllegalArgumentException("Server socket needs a local port");
            return new PlatformSocket(address.connect(true), mode, timeouts);
        }
        if (lower.startsWith("datagram://")) {
            return new PlatformDatagrams(NetworkAddress.parse(name, true), mode, timeouts);
        }
        String path;
        if (name.startsWith("resource://")) {
            path = name.substring("resource://".length());
        } else if (name.startsWith("resource:")) {
            path = name.substring("resource:".length());
        } else {
            int colon = name.indexOf(':');
            int slash = name.indexOf('/');
            if (colon > 0 && (slash < 0 || colon < slash)) {
                throw new ConnectionNotFoundException("unsupported protocol: " + name);
            }
            path = name;
        }
        if (path.startsWith("/")) {
            path = path.substring(1);
        }
        byte[] data = nanojava.Resources.read(path);
        if (data == null) {
            throw new ConnectionNotFoundException("not found: " + name);
        }
        return new ResourceConnection(data, mode);
    }

    public static DataInputStream openDataInputStream(String name) throws IOException {
        return new DataInputStream(openInputStream(name));
    }

    public static DataOutputStream openDataOutputStream(String name) throws IOException {
        return new DataOutputStream(openOutputStream(name));
    }

    public static InputStream openInputStream(String name) throws IOException {
        Connection c = open(name, READ);
        if (!(c instanceof InputConnection)) {
            c.close();
            throw new IllegalArgumentException("not an input connection: " + name);
        }
        try {
            return ((InputConnection) c).openInputStream();
        } finally {
            c.close();
        }
    }

    public static OutputStream openOutputStream(String name) throws IOException {
        Connection c = open(name, WRITE);
        if (!(c instanceof OutputConnection)) {
            c.close();
            throw new IllegalArgumentException("not an output connection: " + name);
        }
        if (c instanceof PlatformSocket) {
            try {
                return ((OutputConnection) c).openOutputStream();
            } finally {
                c.close();
            }
        }
        return ((OutputConnection) c).openOutputStream();
    }
}
