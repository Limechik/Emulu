package javax.microedition.io;

import java.io.IOException;
import java.io.InterruptedIOException;
import nanojava.Sockets;

final class PlatformListener implements ServerSocketConnection {
    private int handle;
    private final int mode;
    private final boolean timeouts;

    PlatformListener(int port, int mode, boolean timeouts) throws IOException {
        handle = NetworkAddress.checked(Sockets.bind(port, true));
        this.mode = mode;
        this.timeouts = timeouts;
    }

    private int connection() throws IOException {
        if (handle == 0) throw new InterruptedIOException("Server socket closed");
        return handle;
    }

    public StreamConnection acceptAndOpen() throws IOException {
        long deadline = NetworkAddress.deadline(timeouts);
        int result;
        while ((result = Sockets.accept(connection())) == Sockets.AGAIN) {
            NetworkAddress.waitForIO(deadline);
        }
        return new PlatformSocket(NetworkAddress.checked(result), mode, timeouts);
    }

    public String getLocalAddress() throws IOException { return Sockets.address(connection(), true); }
    public int getLocalPort() throws IOException { return NetworkAddress.checked(Sockets.port(connection(), true)); }

    public void close() {
        Sockets.close(handle);
        handle = 0;
    }
}
